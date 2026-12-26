import AppKit

func checkPrivacy(_ image: CGImage) throws {
    let cases: [(String, PrivacyScan.Category)] = [
        ("test@example.org", .email), ("0912-345-678", .phone), ("02-2345-6789", .phone),
        ("A123456789", .identity), ("192.168.0.1", .ip), ("4111 1111 1111 1111", .card),
        ("api_key = DEMO_SAMPLE", .secret), ("Bearer DEMO_TOKEN", .secret), ("ghp_example123", .secret)
    ]
    for (line, category) in cases {
        precondition(PrivacyScan.matches(line).first?.0 == category, line)
    }
    precondition(PrivacyScan.matches("聯絡 test@example.org 及 0912-345-678").count == 2)
    precondition(PrivacyScan.matches("Hello 2026").isEmpty)
    let region = PrivacyScan.pixels(CGRect(x: 0, y: 0.75, width: 0.5, height: 0.25),
                                    size: CGSize(width: 100, height: 100), face: true)
    precondition(region.minY == 0 && region.minX == 0 && region.maxY == 31)
    print("PASS: privacy patterns, multiple matches, face margin and flipped coordinates")
    let doc = RedactionImage(image)
    doc.put(Annotation(.text, ink: .standard, at: CGPoint(x: 4, y: 2), text: "Test"))
    let initial = try doc.pngData()
    doc.markExported()
    try doc.redact([CGRect(x: 0, y: 0, width: 75, height: 45), CGRect(x: 87, y: 62, width: 30, height: 25)])
    let after = try doc.pngData()
    let bytes = pixels(try ImageInput.data(after).decode())
    for (x,y) in [(9,13),(99,70)] {
        let index = (y * image.width + x) * 4
        precondition(Array(bytes[index..<(index + 4)]) == [0,0,0,255])
    }
    precondition(!doc.isExported)
    try doc.undo()
    let restored = try doc.pngData()
    precondition(restored == initial)
    try doc.redo()
    let replay = try doc.pngData()
    precondition(replay == after)
    print("PASS: batch solid masks over annotations, flattened export and single undo/redo")
}

func checkVision() throws {
    let ctx = CGContext(data: nil, width: 980, height: 230, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 980, height: 230))
    let doc = RedactionImage(ctx.makeImage()!)
    let ink = Ink(red: 0, green: 0, blue: 0, width: 12)
    doc.put(Annotation(.text, ink: ink, at: CGPoint(x: 40, y: 30), text: "test@example.org"))
    doc.put(Annotation(.text, ink: ink, at: CGPoint(x: 40, y: 130), text: "192.168.10.15"))
    let scan = try PrivacyScan.read(doc.flattened(), detect: true)
    print("Vision synthetic result:", scan.text, scan.findings.map { $0.category })
    precondition(scan.findings.contains { $0.category == .email && $0.rect.midY < 115 })
    precondition(scan.findings.contains { $0.category == .ip && $0.rect.midY > 115 })
    print("PASS: real Vision OCR and face request on synthetic content")
}
