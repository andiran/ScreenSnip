import Vision
import IOKit.ps
import AppKit

// Shared by the editor and one foreground scan. Cancelling stops the request that is
// running, so the user does not wait for the current region to finish.
final class ScanControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var active: VNRequest?
    private let progress: @Sendable (_ region: Int, _ total: Int) -> Void

    init(progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) { self.progress = progress }

    func cancel() {
        lock.lock()
        cancelled = true
        let request = active
        lock.unlock()
        request?.cancel()
    }

    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
    }

    // Also follows a background request that a foreground command has taken over.
    func follow(_ request: VNRequest?) {
        lock.lock()
        active = request
        lock.unlock()
    }

    func report(_ region: Int, of total: Int) { progress(region, total) }
}

struct PrivacyScan {
    enum Category: String {
        case email, phone, identity, ip, secret, card, face
        var label: String {
            switch self {
            case .email: return "Email"
            case .phone: return L.text("電話", "Phone")
            case .identity: return L.text("身分證字號", "Taiwan ID")
            case .ip: return "IP"
            case .secret: return "API Key / Token"
            case .card: return L.text("卡號", "Card number")
            case .face: return L.text("人臉", "Face")
            }
        }
    }
    struct Finding {
        let category: Category
        let rect: CGRect
    }
    // One revision only. Keep value types, never Vision observations or image buffers.
    struct Cache {
        let contentID: UUID
        let detect: Bool
        let result: PrivacyScan

        func matches(_ id: UUID) -> Bool { id == contentID }

        func resolve(_ snapshot: RedactionImage, detect: Bool, control: ScanControl? = nil) throws -> (CGImage, PrivacyScan) {
            if !detect && self.detect { return (snapshot.image, PrivacyScan(text: result.text)) }
            var resolved = result
            // Only unedited OCR snapshots can have deferred work.
            try resolved.finishDenseText(snapshot.image, detect: self.detect, control: control)
            if !detect { return (snapshot.image, resolved) }
            let image = try snapshot.flattened()
            if self.detect { return (image, result) }
            let faces = VNDetectFaceRectanglesRequest()
            try PrivacyScan.perform([faces], on: image, control: control)
            var combined = PrivacyScan(text: resolved.text, findings: resolved.textRegions)
            combined.appendFaces(faces, size: CGSize(width: image.width, height: image.height))
            return (image, combined)
        }
    }

    var text = ""
    var findings: [Finding] = []
    // OCR keeps exact candidate ranges for a later privacy scan, without exposing them to the text UI.
    var textRegions: [Finding] = []
    var pendingTiles: [DenseText.Tile] = []
    var lineCenters: [CGFloat] = []
    var lineRects: [CGRect] = []
    // Vision can take a region, or some of its lines, for upside-down text and misread it.
    var lineInverted: [Bool] = []

    private static let patterns: [(Category, String)] = [
        (.secret, #"(?i)(?:\b(?:api[_ -]?key|access[_ -]?token|token|secret|password)\s*[:=]|\bbearer\s+|\b(?:sk-|gh[pousr]_|github_pat_|xox[baprs]-|AKIA)[A-Za-z0-9_-]{6,}|\beyJ[\w-]+\.[\w-]+\.)\S*(?:[ \t]+\S+)?"#),
        (.email, #"[\w.%+\-]+\s*@\s*[\w.-]+\.[a-zA-Z]{2,}"#),
        (.identity, #"(?i)(?<![A-Z0-9])[A-Z][1289][0-9]{8}(?![0-9])"#),
        (.ip, #"(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])"#),
        (.card, #"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)"#),
        (.phone, #"(?<!\d)(?:\+?886[ -]?|\(?0)(?:9\d{2}|\d{1,2}\)?)[ -]?\d{3,4}[ -]?\d{3,4}(?!\d)|\+\d{1,3}(?:[ ()-]*\d){7,12}"#)
    ]
    private static let rules = patterns.map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

    static func matches(_ line: String) -> [(Category, Range<String.Index>)] {
        var found: [(Category, Range<String.Index>)] = []
        let fullRange = NSRange(line.startIndex..., in: line)
        let bytes = line.utf8
        // ICU \d includes non-ASCII decimal digits. Only skip impossible matches.
        let hasDigit = bytes.contains { (48...57).contains($0) } ||
            line.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
        for (category, rule) in rules {
            switch category {
            case .email: guard bytes.contains(UInt8(ascii: "@")) else { continue }
            case .ip: guard hasDigit && bytes.contains(UInt8(ascii: ".")) else { continue }
            case .identity, .card, .phone: guard hasDigit else { continue }
            case .secret, .face: break
            }
            for result in rule.matches(in: line, range: fullRange) {
                guard let range = Range(result.range, in: line),
                      !found.contains(where: { $0.1.overlaps(range) }) else { continue }
                found.append((category, range))
            }
        }
        return found
    }

    static func pixels(_ box: CGRect, size: CGSize, face: Bool = false) -> CGRect {
        let rect = CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                          width: box.width * size.width, height: box.height * size.height)
        let pad = max(3, rect.height * (face ? 0.22 : 0.15))
        return rect.insetBy(dx: -pad, dy: -pad).integral.intersection(CGRect(origin: .zero, size: size))
    }

    static func analyze(_ snapshot: RedactionImage, detect: Bool, cached: Cache?,
                        control: ScanControl? = nil) throws -> (CGImage, PrivacyScan) {
        if let cached { return try cached.resolve(snapshot, detect: detect, control: control) }
        let image = try snapshot.flattened()
        return (image, try read(image, detect: detect, control: control))
    }

    static func read(_ image: CGImage, detect: Bool, request: VNRecognizeTextRequest = VNRecognizeTextRequest(),
                     deferDense: Bool = false, control: ScanControl? = nil) throws -> Self {
        var scan = try recognize(image, detect: detect, request: request, control: control)
        try Task.checkCancellation()
        scan.pendingTiles = DenseText.tiles(image)
        if scan.pendingTiles.isEmpty { scan.lineCenters = []; scan.lineRects = []; scan.lineInverted = [] }
        else if !deferDense { try scan.finishDenseText(image, detect: detect, control: control) }
        return scan
    }

    private static func perform(_ requests: [VNRequest], on image: CGImage, control: ScanControl?) throws {
        try control?.check()
        control?.follow(requests.first)
        defer { control?.follow(nil) }
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform(requests) } catch {
            // Report the cancellation rather than the Vision error it causes.
            try control?.check()
            throw error
        }
        try control?.check()
    }

    private static func recognize(_ image: CGImage, detect: Bool, request: VNRecognizeTextRequest,
                                  control: ScanControl?) throws -> Self {
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["zh-Hant", "en-US", "zh-Hans"].filter(supported.contains)
        let faces = detect ? VNDetectFaceRectanglesRequest() : nil
        let requests: [VNRequest] = faces.map { [request, $0] } ?? [request]
        try perform(requests, on: image, control: control)
        let size = CGSize(width: image.width, height: image.height)
        var scan = Self()
        var lines: [String] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let line = candidate.string
            lines.append(line)
            scan.lineCenters.append((1 - observation.boundingBox.midY) * size.height)
            scan.lineInverted.append(observation.topLeft.y < observation.bottomLeft.y)
            let bounds = observation.boundingBox
            scan.lineRects.append(CGRect(x: bounds.minX * size.width, y: (1 - bounds.maxY) * size.height,
                                         width: bounds.width * size.width, height: bounds.height * size.height))
            for (kind, range) in matches(line) {
                let box = (try? candidate.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                scan.findings.append(Finding(category: kind, rect: pixels(box, size: size)))
            }
        }
        scan.text = lines.joined(separator: "\n")
        if let faces {
            scan.appendFaces(faces, size: size)
        } else {
            scan.textRegions = scan.findings
            scan.findings = []
        }
        return scan
    }

    private struct Line {
        let text: String
        let center: CGFloat
        let rect: CGRect
        let inverted: Bool
    }

    // Recognized lines in the coordinates of the whole image.
    private func placedLines(in crop: CGRect) -> [Line] {
        zip(text.components(separatedBy: "\n"), lineCenters.indices).map { text, i in
            Line(text: text, center: crop.minY + lineCenters[i],
                 rect: lineRects[i].offsetBy(dx: crop.minX, dy: crop.minY), inverted: lineInverted[i])
        }
    }

    private static func recognize(_ image: CGImage, in crop: CGRect, control: ScanControl?) throws -> Self {
        try autoreleasepool {
            guard let part = image.cropping(to: crop) else { throw ImageError.rendering }
            return try recognize(part, detect: false, request: VNRecognizeTextRequest(), control: control)
        }
    }

    // Keep the whole-image pass authoritative. A crop can only add information.
    private mutating func finishDenseText(_ image: CGImage, detect: Bool, control: ScanControl?) throws {
        guard !pendingTiles.isEmpty else { return }
        let original = text.components(separatedBy: "\n")
        var extra: [Line] = []
        let faces = findings.filter { $0.category == .face }
        var regions = detect ? findings.filter { $0.category != .face } : textRegions
        var retries = max(8, pendingTiles.count / 2)
        func samePlace(_ a: Line, _ b: Line) -> Bool {
            // Padding makes adjacent text on a row overlap slightly, so require half the shorter line.
            let shared = min(a.rect.maxX, b.rect.maxX) - max(a.rect.minX, b.rect.minX)
            return abs(a.center - b.center) < 12 && shared > min(a.rect.width, b.rect.width) / 2
        }
        let known = placedLines(in: CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height)))
        for (index, tile) in pendingTiles.enumerated() {
            try Task.checkCancellation()
            control?.report(index + 1, of: pendingTiles.count)
            let local = try Self.recognize(image, in: tile.crop, control: control)
            var lines = local.placedLines(in: tile.crop)
            // Neighbouring regions measure a line on their boundary slightly differently, so each
            // could leave it to the other. Accept a margin on both sides and drop repeats.
            for item in local.textRegions {
                let rect = item.rect.offsetBy(dx: tile.crop.minX, dy: tile.crop.minY)
                guard tile.owns(rect.midY, margin: 40) else { continue }
                if !regions.contains(where: { $0.category == item.category && $0.rect.contains(rect) }) {
                    regions.append(Finding(category: item.category, rect: rect))
                }
            }

            // Reread lines taken for upside-down text, unless the whole-image pass has them upright.
            // The budget bounds the extra work when the page really is upside down.
            for attempt in 0..<3 where retries > 0 {
                let misread = lines.filter { line in
                    line.inverted && !known.contains { !$0.inverted && samePlace($0, line) }
                }
                guard let first = misread.first else { break }
                try Task.checkCancellation()
                retries -= 1
                // A few lines need only their surroundings. A whole region needs a shifted crop.
                let area = misread.dropFirst().reduce(first.rect) { $0.union($1.rect) }
                    .insetBy(dx: attempt == 0 ? -300 : -40, dy: attempt == 0 ? -80 : -40).integral.intersection(tile.crop)
                let isolated = area.width * area.height < tile.crop.width * tile.crop.height * 0.8
                let crop = isolated ? area : tile.alternatives(height: image.height)[attempt]
                let again = try Self.recognize(image, in: crop, control: control)
                for line in again.placedLines(in: crop) where !line.inverted {
                    // Keep a line that replaces misread text even if it repeats its neighbour.
                    let count = lines.count
                    lines.removeAll { $0.inverted && samePlace($0, line) }
                    if lines.count < count || !lines.contains(where: { samePlace($0, line) }) { lines.append(line) }
                }
                for item in again.textRegions {
                    let rect = item.rect.offsetBy(dx: crop.minX, dy: crop.minY)
                    guard tile.owns(rect.midY, margin: 40) else { continue }
                    // Values around the misread lines were already found. Skip boxes that match them.
                    if !regions.contains(where: {
                        $0.category == item.category && $0.rect.minX <= rect.minX + 4 && $0.rect.maxX >= rect.maxX - 4
                            && $0.rect.minY <= rect.midY && $0.rect.maxY >= rect.midY && $0.rect.height >= rect.height * 0.8
                    }) {
                        regions.append(Finding(category: item.category, rect: rect))
                    }
                }
            }

            let earlier = extra
            for line in lines where tile.owns(line.center, margin: 12) {
                let duplicate = (known + earlier).contains { samePlace($0, line) && $0.text.contains(line.text) }
                if !duplicate { extra.append(line) }
            }
        }
        // Preserve the original order, inserting additional observations by vertical position.
        if !extra.isEmpty {
            var lines: [String] = []
            var additions = extra.sorted { $0.center < $1.center }[...]
            for (center, line) in zip(lineCenters, original) {
                while let next = additions.first, next.center < center {
                    lines.append(additions.removeFirst().text)
                }
                lines.append(line)
            }
            lines.append(contentsOf: additions.map(\.text))
            text = lines.joined(separator: "\n")
        }
        if detect { findings = regions + faces } else { textRegions = regions }
        pendingTiles = []
        lineCenters = []
        lineRects = []
        lineInverted = []
    }

    private mutating func appendFaces(_ request: VNDetectFaceRectanglesRequest, size: CGSize) {
        for face in request.results ?? [] {
            findings.append(Finding(category: .face, rect: Self.pixels(face.boundingBox, size: size, face: true)))
        }
        findings.removeAll { $0.rect.isEmpty }
    }
}

// Only unedited, visible large images are eligible. A foreground command takes
// ownership of an active job, so it cannot be cancelled by a window focus change.
@MainActor final class ScanPreparation {
    private var delay: Task<Void, Never>?
    private var running: Task<PrivacyScan, Error>?
    var isRunning: Bool { running != nil }
    private(set) var request: VNRecognizeTextRequest?
    private(set) var id: UUID?
    private var powerMonitor: Task<Void, Never>?
    private var lastRevision: UUID?
    private var lastChange: TimeInterval = -.infinity
    private var lastStart: TimeInterval = -.infinity

    static var powerAllowsWork: Bool {
        let process = ProcessInfo.processInfo
        guard !process.isLowPowerModeEnabled, process.thermalState == .nominal,
              let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == kIOPSACPowerValue
    }

    // A small synthetic line exercises recognition without accessing any document.
    nonisolated static func warmUp(_ request: VNRecognizeTextRequest) throws {
        guard let context = CGContext(data: nil, width: 384, height: 96, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ImageError.rendering }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 384, height: 96))
        context.textPosition = CGPoint(x: 20, y: 32)
        let text = NSAttributedString(string: "Sample 123", attributes: [
            .font: CTFontCreateWithName("Helvetica" as CFString, 40, nil)
        ])
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        guard let image = context.makeImage() else { throw ImageError.rendering }
        _ = try PrivacyScan.read(image, detect: false, request: request)
    }

    // Observe unplugging, thermal and Low Power Mode changes only during speculative work.
    private func monitorPower() {
        powerMonitor = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
                guard let self else { return }
                if !Self.powerAllowsWork { self.cancel(); return }
            }
        }
    }

    func warmWhenIdle() {
        delay = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self, Self.powerAllowsWork else { return }
            let request = VNRecognizeTextRequest()
            self.request = request
            self.monitorPower()
            await Task.detached(priority: .utility) {
                try? autoreleasepool { try Self.warmUp(request) }
            }.value
            if self.request === request { self.reset() }
        }
    }

    func cancel() {
        delay?.cancel()
        running?.cancel()
        request?.cancel()
        reset()
    }

    private func reset() {
        powerMonitor?.cancel()
        powerMonitor = nil
        id = nil
        delay = nil
        running = nil
        request = nil
    }

    func take(_ revision: UUID) -> Task<PrivacyScan, Error>? {
        guard id == revision, let running else { cancel(); return nil }
        reset()
        return running
    }

    static func delayMilliseconds(sinceChange: TimeInterval) -> UInt64 {
        sinceChange < 0.8 ? 700 : 180
    }

    func schedule(_ document: RedactionImage, monitor: Bool = true, allowed: @escaping () -> Bool,
                  completion: @escaping (PrivacyScan.Cache) -> Void) {
        let revision = document.contentID
        if id == revision { return }
        cancel()
        guard document.image.width * document.image.height >= 8_000_000,
              document.annotations.isEmpty, !document.canUndo, !document.canRedo,
              ProcessInfo.processInfo.systemUptime - lastStart >= 15 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let interval = lastRevision == revision ? TimeInterval.infinity : now - lastChange
        lastRevision = revision
        lastChange = now
        let delayMS = Self.delayMilliseconds(sinceChange: interval)
        id = revision
        delay = Task { [weak self, weak document] in
            try? await Task.sleep(nanoseconds: delayMS * 1_000_000)
            guard !Task.isCancelled, let self, self.id == revision else { return }
            guard let document, document.contentID == revision, allowed() else { self.reset(); return }
            if monitor { self.monitorPower() }
            self.start(document.image, revision: revision, completion: completion)
        }
    }

    private func start(_ image: CGImage, revision: UUID, completion: @escaping (PrivacyScan.Cache) -> Void) {
        lastStart = ProcessInfo.processInfo.systemUptime
        let request = VNRecognizeTextRequest()
        self.request = request
        let job = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            return try autoreleasepool { try PrivacyScan.read(image, detect: false, request: request, deferDense: true) }
        }
        running = job
        Task { [weak self] in
            let result = try? await job.value
            guard let self, self.request === request else { return }
            self.reset()
            if let result { completion(.init(contentID: revision, detect: false, result: result)) }
        }
    }
}

extension L {
    static var privacy: String { text("智慧遮蔽", "Smart Redact") }
    static var ocr: String { text("辨識文字", "Recognize Text") }
    static var scanning: String { text("正在本機辨識… 按 Esc 取消", "Analyzing on this Mac… Esc cancels") }
    static func scanning(_ region: Int, of total: Int) -> String {
        text("正在補掃 \(region)/\(total)… 按 Esc 取消", "Scanning region \(region) of \(total)… Esc cancels")
    }
    static var cancellingScan: String { text("正在取消…", "Cancelling…") }
    static var scanCancelled: String { text("已取消辨識，圖片未變更。", "Analysis cancelled. The image is unchanged.") }
}

// NSTableView requests crops only for visible rows. Selection outlives recycled views.
@MainActor final class PrivacyRows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    private let items: [PrivacyScan.Finding]
    private let image: CGImage
    private var excluded = IndexSet()
    private let rowID = NSUserInterfaceItemIdentifier("candidate")

    init(_ items: [PrivacyScan.Finding], image: CGImage) {
        self.items = items
        self.image = image
        super.init()
        table.headerView = nil
        table.rowHeight = 68
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        let column = NSTableColumn(identifier: rowID)
        column.width = 469
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
    }

    var selected: [CGRect] {
        items.indices.compactMap { excluded.contains($0) ? nil : items[$0].rect }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    @objc private func toggle(_ sender: NSButton) {
        if sender.state == .on { excluded.remove(sender.tag) }
        else { excluded.insert(sender.tag) }
    }

    private final class Row: NSTableCellView {
        let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        let preview = NSImageView(frame: CGRect(x: 170, y: 3, width: 296, height: 62))

        override init(frame: NSRect) {
            super.init(frame: frame)
            check.frame = CGRect(x: 8, y: 20, width: 157, height: 28)
            preview.imageScaling = .scaleProportionallyUpOrDown
            addSubview(check)
            addSubview(preview)
        }

        required init?(coder: NSCoder) { fatalError() }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let view = tableView.makeView(withIdentifier: rowID, owner: self) as? Row
            ?? Row(frame: CGRect(x: 0, y: 0, width: 469, height: 68))
        view.identifier = rowID
        let item = items[row]
        view.check.title = "\(row + 1). " + item.category.label
        view.check.tag = row
        view.check.target = self
        view.check.action = #selector(toggle(_:))
        view.check.state = excluded.contains(row) ? .off : .on
        view.preview.image = image.cropping(to: item.rect).map { NSImage(cgImage: $0, size: .zero) }
        return view
    }
}

@MainActor enum PrivacyReview {
    static func show(_ result: PrivacyScan, image: CGImage, color: MaskColor) -> [CGRect] {
        let alert = NSAlert()
        alert.messageText = L.privacy + " · \(result.findings.count)"
        alert.informativeText = L.text("勾選要以 \(color.hex) 遮蔽的區域。辨識可能有誤或遺漏，分享前請再檢查。",
                                     "Check the regions to cover with \(color.hex). Review the image for mistakes and missed details before sharing.")
        let height = CGFloat(result.findings.count * 68)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 490, height: min(height, 340)))
        scroll.hasVerticalScroller = true
        let rows = PrivacyRows(result.findings, image: image)
        scroll.documentView = rows.table
        rows.table.reloadData()
        alert.accessoryView = scroll
        alert.addButton(withTitle: L.text("遮蔽所選項目", "Redact Selected"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return [] }
        return rows.selected
    }

    static func copyText(_ text: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = L.ocr
        alert.informativeText = L.text("反白部分文字即可只複製選取範圍，未選取則複製全部。", "Select a passage to copy it, or leave it unselected to copy everything.")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = CGRect(x: 0, y: 0, width: 460, height: 250)
        guard let view = scroll.documentView as? NSTextView else { return false }
        view.isEditable = false
        view.isSelectable = true
        view.font = .systemFont(ofSize: 15)
        view.textContainerInset = CGSize(width: 8, height: 8)
        view.string = text
        alert.accessoryView = scroll
        alert.addButton(withTitle: L.copy)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        let range = view.selectedRange()
        let output = range.length == 0 ? text : (text as NSString).substring(with: range)
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        return NSPasteboard.general.setString(output, forType: .string)
    }
}
