import AppKit
import CryptoKit
import Vision

// Run each mode in a fresh process. Only synthetic fixture digests leave memory.
@MainActor func checkLargeVision(detect: Bool) throws {
    if CommandLine.arguments.contains("--warm") {
        let start = DispatchTime.now().uptimeNanoseconds
        try autoreleasepool { try ScanPreparation.warmUp(VNRecognizeTextRequest()) }
        print("WARM ms", (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        if CommandLine.arguments.contains("--warm-only") { return }
    }
    for (width, height, rows, size) in [(4000,12000,24,68), (3840,2160,24,68),
                                        (2000,12000,24,68), (2000,12000,200,32), (4000,12000,200,32)] {
        try autoreleasepool {
            let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let font = CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
            var targets: [(PrivacyScan.Category, CGRect)] = []
            for i in 0..<rows {
                let text = NSAttributedString(string: "訂單 Test \(1000+i)   demo@example.org   192.168.10.15",
                                              attributes: [.font: font, .foregroundColor: NSColor.black])
                ctx.textPosition = CGPoint(x: 60, y: height-60-i*((height-120)/(rows-1)))
                let line = CTLineCreateWithAttributedString(text)
                let baseline = CGFloat(height) - ctx.textPosition.y
                for (category, value) in [(PrivacyScan.Category.email, "demo@example.org"), (.ip, "192.168.10.15")] {
                    let range = (text.string as NSString).range(of: value)
                    let x = CTLineGetOffsetForStringIndex(line, range.location, nil)
                    let end = CTLineGetOffsetForStringIndex(line, NSMaxRange(range), nil)
                    targets.append((category, CGRect(x: 60+x, y: baseline-CTFontGetCapHeight(font),
                                                     width: end-x, height: CTFontGetCapHeight(font)+CTFontGetDescent(font))))
                }
                CTLineDraw(line, ctx)
            }
            let doc = RedactionImage(ctx.makeImage()!)
            if CommandLine.arguments.contains("--prepare") {
                try checkPreparation(doc)
                return
            }
            var samples = [Int]()
            var first: PrivacyScan?
            for _ in 0..<3 {
                let start = DispatchTime.now().uptimeNanoseconds
                let (_, scan) = try PrivacyScan.analyze(doc.snapshot(), detect: detect, cached: nil)
                samples.append(Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000))
                if let first {
                    precondition(first.text == scan.text && first.findings.map(\.category) == scan.findings.map(\.category)
                                 && first.findings.map(\.rect) == scan.findings.map(\.rect))
                } else { first = scan }
            }
            let scan = first!
            if CommandLine.arguments.contains("--switch-mode") {
                let cache = PrivacyScan.Cache(contentID: doc.contentID, detect: detect, result: scan)
                let start = DispatchTime.now().uptimeNanoseconds
                let (_, other) = try cache.resolve(doc.snapshot(), detect: !detect)
                let elapsed = (DispatchTime.now().uptimeNanoseconds - start) / 1000
                precondition(other.text == scan.text)
                let otherSignature = other.text + other.findings.map { "\($0.category.rawValue)\($0.rect)" }.joined()
                let otherDigest = SHA256.hash(data: Data(otherSignature.utf8)).map { String(format: "%02x", $0) }.joined()
                print("SWITCH", !detect, width, height, rows, otherDigest, "us", elapsed)
            }
            let signature = scan.text + scan.findings.map { "\($0.category.rawValue)\($0.rect)" }.joined()
            let digest = SHA256.hash(data: Data(signature.utf8)).map { String(format: "%02x", $0) }.joined()
            let emails = scan.text.components(separatedBy: "demo@example.org").count - 1
            let ips = scan.text.components(separatedBy: "192.168.10.15").count - 1
            if rows == 200 {
                let regions = detect ? scan.findings : scan.textRegions
                let reference = try PrivacyScan.read(doc.image, detect: detect, deferDense: true)
                precondition(!reference.pendingTiles.isEmpty && scan.pendingTiles.isEmpty)
                let previous = detect ? reference.findings : reference.textRegions
                for old in previous {
                    precondition(regions.contains { $0.category == old.category && $0.rect == old.rect })
                }
                var output = scan.text.split(separator: "\n")[...]
                for line in reference.text.split(separator: "\n") {
                    guard let index = output.firstIndex(of: line) else { preconditionFailure("Lost OCR line") }
                    output = output[output.index(after: index)...]
                }
                let covered = targets.filter { category, box in
                    regions.contains { $0.category == category && $0.rect.contains(box) }
                }
                let ids = (1000..<1200).filter { scan.text.contains(String($0)) }.count
                precondition(covered.count >= 360 && ids >= 180 && emails >= 100 && ips >= 180)
                print("DENSE", width, "ids", ids, "covered email", covered.filter { $0.0 == .email }.count,
                      "ip", covered.filter { $0.0 == .ip }.count)
            }
            if rows == 24 {
                precondition(DenseText.tiles(doc.image).isEmpty)
                precondition(emails > 0 && ips > 0 && (!detect || !scan.findings.isEmpty))
            }
            print("LARGE", detect, width, height, rows, emails, ips, scan.findings.count, digest, "ms", samples)
        }
    }
}

@MainActor private func checkPreparation(_ doc: RedactionImage) throws {
    precondition(ScanPreparation.delayMilliseconds(sinceChange: 1) == 180)
    precondition(ScanPreparation.delayMilliseconds(sinceChange: 0.2) == 700)
    let preparation = ScanPreparation()
    let id = doc.contentID
    func wait(_ done: () -> Bool) {
        let limit = Date().addingTimeInterval(90)
        while !done() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
        precondition(done())
    }
    preparation.schedule(doc, monitor: false, allowed: { false }) { _ in preconditionFailure() }
    wait { preparation.id == nil }
    preparation.schedule(doc, monitor: false, allowed: { true }) { _ in preconditionFailure() }
    precondition(preparation.take(id) == nil && preparation.id == nil)
    var prepared: PrivacyScan.Cache?
    let begin = DispatchTime.now().uptimeNanoseconds
    preparation.schedule(doc, monitor: false, allowed: { true }) { prepared = $0 }
    preparation.schedule(doc, monitor: false, allowed: { true }) { _ in preconditionFailure() }
    wait { prepared != nil }
    let ready = DispatchTime.now().uptimeNanoseconds
    let (_, text) = try PrivacyScan.analyze(doc.snapshot(), detect: false, cached: prepared)
    let copied = DispatchTime.now().uptimeNanoseconds
    let completeCache = PrivacyScan.Cache(contentID: id, detect: false, result: text)
    let (_, smart) = try PrivacyScan.analyze(doc.snapshot(), detect: true, cached: completeCache)
    let complete = DispatchTime.now().uptimeNanoseconds
    let direct = try PrivacyScan.read(doc.image, detect: true)
    precondition(text.text == direct.text && smart.text == direct.text)
    precondition(smart.findings.map(\.rect) == direct.findings.map(\.rect))
    precondition(smart.findings.map(\.category) == direct.findings.map(\.category))
    print("PREP", doc.image.width, doc.image.height, "ready/ms", (ready-begin)/1_000_000,
          "ocr/us", (copied-ready)/1000, "smart/ms", (complete-copied)/1_000_000)
    let join = ScanPreparation()
    var joined: PrivacyScan?
    join.schedule(doc, monitor: false, allowed: { true }) { _ in preconditionFailure() }
    wait { join.isRunning }
    let task = join.take(id)!
    Task { joined = try await task.value }
    wait { joined != nil }
    precondition(joined != nil && join.id == nil)
    let joinedCache = PrivacyScan.Cache(contentID: id, detect: false, result: joined!)
    let (_, output) = try PrivacyScan.analyze(doc.snapshot(), detect: false, cached: joinedCache)
    precondition(output.text == direct.text && output.pendingTiles.isEmpty)
    let saved = PrivacyScan.Cache(contentID: id, detect: false, result: output)
    let (_, redaction) = try saved.resolve(doc.snapshot(), detect: true)
    precondition(redaction.findings.map(\.rect) == direct.findings.map(\.rect))
    precondition(redaction.findings.map(\.category) == direct.findings.map(\.category))
}
