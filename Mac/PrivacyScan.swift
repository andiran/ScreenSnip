import Vision
import AppKit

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
    var text = ""
    var findings: [Finding] = []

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
        for (category, rule) in rules {
            for result in rule.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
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

    static func read(_ image: CGImage, detect: Bool) throws -> Self {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["zh-Hant", "en-US", "zh-Hans"].filter(supported.contains)
        let faces = VNDetectFaceRectanglesRequest()
        let requests: [VNRequest] = detect ? [request, faces] : [request]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform(requests)
        let size = CGSize(width: image.width, height: image.height)
        var scan = Self()
        var lines: [String] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            lines.append(candidate.string)
            guard detect else { continue }
            for (kind, range) in matches(candidate.string) {
                let box = (try? candidate.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                scan.findings.append(Finding(category: kind, rect: pixels(box, size: size)))
            }
        }
        scan.text = lines.joined(separator: "\n")
        for face in faces.results ?? [] where detect {
            scan.findings.append(Finding(category: .face, rect: pixels(face.boundingBox, size: size, face: true)))
        }
        scan.findings.removeAll { $0.rect.isEmpty }
        return scan
    }
}

extension L {
    static var privacy: String { text("智慧遮蔽", "Smart Redact") }
    static var ocr: String { text("辨識文字", "Recognize Text") }
    static var scanning: String { text("正在本機辨識…", "Analyzing on this Mac…") }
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
        let list = NSView(frame: CGRect(x: 0, y: 0, width: 469, height: height))
        var checks: [NSButton] = []
        for (index, item) in result.findings.enumerated() {
            let y = height - CGFloat((index + 1) * 68)
            let check = NSButton(checkboxWithTitle: "\(index + 1). " + item.category.label, target: nil, action: nil)
            check.frame = CGRect(x: 8, y: y + 20, width: 157, height: 28)
            check.state = .on
            list.addSubview(check)
            checks.append(check)
            let preview = NSImageView(frame: CGRect(x: 170, y: y + 3, width: 296, height: 62))
            if let crop = image.cropping(to: item.rect) {
                preview.image = NSImage(cgImage: crop, size: .zero)
                preview.imageScaling = .scaleProportionallyUpOrDown
            }
            list.addSubview(preview)
        }
        scroll.documentView = list
        list.scrollToVisible(CGRect(x: 0, y: height - 1, width: 1, height: 1))
        alert.accessoryView = scroll
        alert.addButton(withTitle: L.text("遮蔽所選項目", "Redact Selected"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return [] }
        return zip(checks, result.findings).compactMap { $0.state == .on ? $1.rect : nil }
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
