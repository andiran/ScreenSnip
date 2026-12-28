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
    precondition(PrivacyScan.matches("測試＠example.org").isEmpty)
    precondition(PrivacyScan.matches("１２３４５６７８９０１２３").first?.0 == .card)
    precondition(PrivacyScan.matches("Bearer test@example.org").map(\.0) == [.secret])
    let region = PrivacyScan.pixels(CGRect(x: 0, y: 0.75, width: 0.5, height: 0.25),
                                    size: CGSize(width: 100, height: 100), face: true)
    precondition(region.minY == 0 && region.minX == 0 && region.maxY == 31)
    print("PASS: privacy patterns, multiple matches, face margin and flipped coordinates")
    let doc = RedactionImage(image)
    doc.put(Annotation(.text, ink: .standard, at: CGPoint(x: 4, y: 2), text: "Test"))
    let cache = PrivacyScan.Cache(contentID: doc.contentID, detect: true, result: PrivacyScan())
    precondition(cache.matches(doc.contentID))
    precondition(!cache.matches(RedactionImage(image).contentID))
    let initial = try doc.pngData()
    doc.markExported()
    try doc.redact([CGRect(x: 0, y: 0, width: 75, height: 45), CGRect(x: 87, y: 62, width: 30, height: 25)])
    precondition(!cache.matches(doc.contentID))
    let masked = doc.contentID
    let after = try doc.pngData()
    let bytes = pixels(try ImageInput.data(after).decode())
    for (x,y) in [(9,13),(99,70)] {
        let index = (y * image.width + x) * 4
        precondition(Array(bytes[index..<(index + 4)]) == [0,0,0,255])
    }
    precondition(!doc.isExported)
    try doc.undo()
    precondition(doc.contentID != masked && doc.contentID != cache.contentID)
    let undone = doc.contentID
    let restored = try doc.pngData()
    precondition(restored == initial)
    try doc.redo()
    precondition(doc.contentID != undone)
    let replay = try doc.pngData()
    precondition(replay == after)
    let beforeMark = doc.contentID
    doc.put(Annotation(.text, ink: .standard, at: .zero, text: "Edit"))
    precondition(doc.contentID != beforeMark)
    // A cancelled scan stops before any recognition starts, with or without a cache.
    let stopped = ScanControl()
    stopped.cancel()
    for cached in [nil, PrivacyScan.Cache(contentID: doc.contentID, detect: false, result: PrivacyScan())] {
        do {
            _ = try PrivacyScan.analyze(doc.snapshot(), detect: true, cached: cached, control: stopped)
            preconditionFailure("Cancelled scan returned a result")
        } catch { precondition(error is CancellationError) }
    }
    print("PASS: scan invalidation across modes, documents, masks, undo, redo and annotations")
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
    let pending = try PrivacyScan.read(doc.flattened(), detect: false)
    let available = PrivacyScan.Cache(contentID: doc.contentID, detect: false, result: pending)
    let (_, text) = try PrivacyScan.analyze(doc.snapshot(), detect: false, cached: available)
    let saved = PrivacyScan.Cache(contentID: doc.contentID, detect: false, result: text)
    let (_, smart) = try saved.resolve(doc.snapshot(), detect: true)
    precondition(smart.findings.map(\.rect) == scan.findings.map(\.rect))
    precondition(smart.findings.map(\.category) == scan.findings.map(\.category))
    print("PASS: joined OCR retains candidate rectangles for subsequent Smart Redact")
    if CommandLine.arguments.contains("--benchmark") {
        try benchmarkPrivacy(doc)
    }
    precondition(scan.findings.contains { $0.category == .email && $0.rect.midY < 115 })
    precondition(scan.findings.contains { $0.category == .ip && $0.rect.midY > 115 })
    print("PASS: real Vision OCR and face request on synthetic content")
}

private func benchmarkPrivacy(_ doc: RedactionImage) throws {
    func median(_ work: () throws -> Void) rethrows -> Double {
        try work()
        var samples = [Double]()
        for _ in 0..<7 {
            let start = CFAbsoluteTimeGetCurrent()
            try work()
            samples.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }
        return samples.sorted()[3]
    }
    let lines = Array(repeating: ["普通文字 Example", "test@example.org", "192.168.10.15",
                                  "0912-345-678", "Page 12", "Bearer DEMO_TOKEN"], count: 200).flatMap { $0 }
    let rules = median {
        precondition(lines.reduce(0) { $0 + PrivacyScan.matches($1).count } == 800)
    }
    print("Privacy rules 1200 lines median ms", rules)
    for detect in [false, true] {
        let original = try PrivacyScan.read(doc.flattened(), detect: detect)
        let cache = PrivacyScan.Cache(contentID: doc.contentID, detect: detect, result: original)
        let repeated = try median {
            let (_, result) = try PrivacyScan.analyze(doc.snapshot(), detect: detect, cached: cache)
            precondition(result.text == original.text)
            precondition(result.findings.map(\.category) == original.findings.map(\.category))
            precondition(result.findings.map(\.rect) == original.findings.map(\.rect))
        }
        print("Vision repeated detect=\(detect) median ms", repeated)
        let elapsed = try median {
            let result = try PrivacyScan.read(doc.flattened(), detect: detect)
            precondition(result.text == "test@example.org\n192.168.10.15")
            precondition(result.findings.map(\.category) == (detect ? [.email, .ip] : []))
        }
        print("Vision detect=\(detect) median ms", elapsed)
    }
}

func checkDenseLayout() {
    let ctx = CGContext(data: nil, width: 2048, height: 4200, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.setFillColor(gray: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 2048, height: 4200))
    precondition(DenseText.tiles(ctx.makeImage()!).isEmpty)
    ctx.setFillColor(gray: 1, alpha: 1)
    for y in stride(from: 10, to: 4200, by: 60) {
        for x in stride(from: 1240, to: 1990, by: 20) {
            ctx.fill(CGRect(x: x, y: y, width: 8, height: 24))
        }
    }
    let tiles = DenseText.tiles(ctx.makeImage()!)
    precondition(tiles.count == 3 && tiles.first?.core.lowerBound == 0 && tiles.last?.core.upperBound == 4200)
    for tile in tiles {
        precondition(tile.crop.minX > 1000 && tile.crop.minX <= 1240 && tile.crop.maxX >= 1990)
        precondition(tile.crop.width * tile.crop.height <= 4_000_000)
    }
    for tile in tiles {
        let alternatives = tile.alternatives(height: 4200)
        precondition(alternatives.count == 3)
        for crop in alternatives {
            precondition(crop != tile.crop || tile.core.upperBound == 4200)
            precondition(crop.minY <= CGFloat(tile.core.lowerBound) && crop.maxY >= CGFloat(tile.core.upperBound))
            precondition(crop.minY >= 0 && crop.maxY <= 4200 && crop.width * crop.height <= 4_000_000)
        }
    }
    // A centre near a boundary belongs to both neighbours, never to neither.
    precondition(tiles[0].owns(CGFloat(tiles[0].core.upperBound) + 3.5, margin: 12))
    precondition(tiles[1].owns(CGFloat(tiles[0].core.upperBound) - 3.5, margin: 12))
    precondition(!tiles[1].owns(CGFloat(tiles[0].core.upperBound) - 13, margin: 12))
    for (a, b) in zip(tiles, tiles.dropFirst()) {
        precondition(a.core.upperBound == b.core.lowerBound && a.crop.intersection(b.crop).height == 160)
    }
    print("PASS: blank and dense dark layouts, offset column, overlap, tile budget and footer")

    // Four columns 1,100 px apart, then the same page with rows shifted across the gutters.
    for gutter in [true, false] {
        let wide = CGContext(data: nil, width: 4400, height: 4200, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        wide.setFillColor(gray: 1, alpha: 1)
        wide.fill(CGRect(x: 0, y: 0, width: 4400, height: 4200))
        wide.setFillColor(gray: 0, alpha: 1)
        for (row, y) in stride(from: 10, to: 4170, by: 60).enumerated() {
            for column in 0..<4 {
                for x in stride(from: 0, to: 700, by: 20) {
                    let shift = gutter ? 0 : row % 12 * 40
                    wide.fill(CGRect(x: 40 + column * 1100 + shift + x, y: y, width: 8, height: 24))
                }
            }
        }
        let tiles = DenseText.tiles(wide.makeImage()!)
        let first = tiles.filter { $0.core.lowerBound == 0 }.map(\.crop)
        precondition(first.count == 2 && tiles.count == 6)
        precondition(tiles.allSatisfy { $0.crop.width <= 2560 && $0.crop.width * $0.crop.height <= 4_000_000 })
        precondition(first.first!.minX <= 40 && first.last!.maxX >= (gutter ? 4028 : 4390))
        for (a, b) in zip(first, first.dropFirst()) {
            if gutter {
                // Splits fall between columns, clear of every stroke.
                precondition(a.maxX == b.minX)
                let position = (Int(a.maxX) - 40) % 1100
                precondition(position >= 688 + 24 && position <= 1100 - 24)
            } else {
                precondition(a.maxX - b.minX >= 636)
            }
        }
    }
    print("PASS: wide pages split at gutters or with overlap")
}
