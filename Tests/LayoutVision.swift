import AppKit
import CryptoKit
import Vision

// Round 5 baseline. Records how recognition behaves on multi-column pages, rows on
// tile boundaries and other typefaces. Quality is printed without a pass mark, so a later
// change can be compared with it. Lost rows at boundaries and empty regions do fail.
// --columns, --wide, --seams and --fonts pick groups, which may run as parallel processes for
// accuracy. Compare durations only from a run with nothing else active. --repeat takes three samples.
// --details lists every target with visible glyphs outside its boxes.
struct LayoutFixture {
    struct Target {
        let category: PrivacyScan.Category
        let value: String
        let rect: CGRect
        let ink: CGRect
        let column: Int
        let row: Int
        let seam: Bool
    }

    let name: String
    let image: CGImage
    let targets: [Target]

    private struct Line {
        let text: String
        let values: [(PrivacyScan.Category, String)]
        let x: CGFloat
        let baseline: CGFloat   // From the top edge.
        var size: CGFloat
        let column: Int
        let row: Int
        var seam = false
    }

    // Every value is unique, so a repeated string in the output is a real duplicate.
    private static func line(_ row: Int, column: Int = 0, x: CGFloat = 60, baseline: CGFloat,
                             size: CGFloat, prefix: String = "訂單 Test ", seam: Bool = false) -> Line {
        let email = "u\(column + 1)\(1000 + row)@example.org", ip = "10.\(column + 1).\(row).15"
        return Line(text: "\(prefix)\(1000 + row)   \(email)   \(ip)", values: [(.email, email), (.ip, ip)],
                    x: x, baseline: baseline, size: size, column: column, row: row, seam: seam)
    }

    private static func draw(_ name: String, width: Int, height: Int = 12000, font: String, _ lines: [Line]) -> Self {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var targets: [Target] = []
        for item in lines {
            let face = CTFontCreateWithName(font as CFString, item.size, nil)
            // A silent fallback would record the wrong typeface.
            precondition(CTFontCopyPostScriptName(face) as String == font, "Missing test font \(font)")
            let text = NSAttributedString(string: item.text, attributes: [.font: face, .foregroundColor: NSColor.black])
            let line = CTLineCreateWithAttributedString(text)
            precondition(item.x + CTLineGetTypographicBounds(line, nil, nil, nil) <= CGFloat(width), "Clipped fixture text")
            ctx.textPosition = CGPoint(x: item.x, y: CGFloat(height) - item.baseline)
            CTLineDraw(line, ctx)
            for (category, value) in item.values {
                let range = (item.text as NSString).range(of: value)
                let start = CTLineGetOffsetForStringIndex(line, range.location, nil)
                let end = CTLineGetOffsetForStringIndex(line, NSMaxRange(range), nil)
                let cap = CTFontGetCapHeight(face)
                let glyphs = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [.font: face]))
                let ink = CTLineGetBoundsWithOptions(glyphs, .useGlyphPathBounds)
                targets.append(Target(category: category, value: value,
                                      rect: CGRect(x: item.x + start, y: item.baseline - cap,
                                                   width: end - start, height: cap + CTFontGetDescent(face)),
                                      ink: CGRect(x: item.x + start + ink.minX, y: item.baseline - ink.maxY,
                                                  width: ink.width, height: ink.height),
                                      column: item.column, row: item.row, seam: item.seam))
            }
        }
        return Self(name: name, image: ctx.makeImage()!, targets: targets)
    }

    private static func page(_ rows: Int = 200, x: CGFloat = 60, column: Int = 0, size: CGFloat = 32,
                             offset: CGFloat = 0, prefix: String = "訂單 Test ") -> [Line] {
        (0..<rows).map {
            line($0, column: column, x: x, baseline: 60 + offset + CGFloat($0 * 11820 / (rows - 1)), size: size, prefix: prefix)
        }
    }

    static func columns() -> [() -> Self] {
        [
            { draw("columns-2", width: 2400, font: "Helvetica",
                   page(size: 28) + page(x: 1240, column: 1, size: 28)) },
            // Rows in the second column sit between rows in the first.
            { draw("columns-2-offset", width: 2400, font: "Helvetica",
                   page(size: 28) + page(x: 1240, column: 1, size: 28, offset: 29)) },
            { draw("columns-3", width: 2400, font: "Helvetica",
                   (0..<3).flatMap { page(x: 60 + CGFloat($0 * 780), column: $0, size: 26, prefix: "") }) }
        ]
    }

    // Shifted rows leave no gutter, so values cross every possible split.
    private static func noGutter() -> Self {
        var lines: [Line] = []
        for row in 0..<200 {
            for column in 0..<6 {
                let x = 60 + column * 560 + row % 14 * 20
                lines.append(line(row, column: column, x: CGFloat(x), baseline: CGFloat(60 + row * 59), size: 26, prefix: ""))
            }
        }
        return draw("wide-no-gutter", width: 4000, font: "Helvetica", lines)
    }

    // Wider than one 2,560 px region.
    static func wide() -> [() -> Self] {
        [
            { draw("columns-4-wide", width: 4000, font: "Helvetica",
                   (0..<4).flatMap { page(x: 60 + CGFloat($0 * 980), column: $0, size: 28) }) },
            // Together the columns leave no blank row between lines.
            { draw("columns-4-offset", width: 4000, font: "Helvetica",
                   (0..<4).flatMap { page(x: 60 + CGFloat($0 * 980), column: $0, size: 28, offset: CGFloat($0 * 15)) }) },
            { noGutter() }
        ]
    }

    // Move one row onto every tile boundary. Offsets are from the boundary to the capital-letter centre.
    private static func seams(_ name: String, offsets: [CGFloat]) -> Self {
        let base = page()
        let cores = DenseText.tiles(draw(name, width: 2000, font: "Helvetica", base).image).map(\.core)
        precondition(cores.count > 2)
        let cap = CTFontGetCapHeight(CTFontCreateWithName("Helvetica" as CFString, 32, nil))
        var lines = base
        for (index, core) in cores.dropFirst().enumerated() {
            let baseline = CGFloat(core.lowerBound) + offsets[index % offsets.count] + cap / 2
            lines.removeAll { abs($0.baseline - baseline) < 50 }
            // Row numbers stay within an IPv4 octet and do not reuse a removed row.
            lines.append(line(210 + index, baseline: baseline, size: 32, seam: true))
        }
        let result = draw(name, width: 2000, font: "Helvetica", lines.sorted { $0.baseline < $1.baseline })
        precondition(DenseText.tiles(result.image).map(\.core) == cores, "Moved rows changed the boundaries")
        return result
    }

    // These capitals are taller than the 160 px shared by neighbouring tiles.
    private static func tallSeams() -> Self {
        let size: CGFloat = 230
        let cap = CTFontGetCapHeight(CTFontCreateWithName("Helvetica" as CFString, size, nil))
        precondition(cap > 160)
        func build(_ cores: [Range<Int>]) -> Self {
            var lines = page()
            for (index, core) in cores.dropFirst().enumerated() {
                let baseline = CGFloat(core.lowerBound) + cap / 2
                lines.removeAll { $0.baseline > baseline - cap - 30 && $0.baseline < baseline + 90 }
                let value = index % 2 == 0 ? "t\(index)@example.org" : "10.9.\(index).15"
                lines.append(Line(text: value, values: [(index % 2 == 0 ? .email : .ip, value)], x: 60,
                                  baseline: baseline, size: size, column: 0, row: 210 + index, seam: true))
            }
            return draw("seam-tall", width: 2000, font: "Helvetica", lines.sorted { $0.baseline < $1.baseline })
        }
        // Wide headings can change the span and therefore the step. Repeat until it settles.
        var cores = DenseText.tiles(draw("seam-tall", width: 2000, font: "Helvetica", page()).image).map(\.core)
        for _ in 0..<5 {
            precondition(cores.count > 2)
            let result = build(cores)
            let next = DenseText.tiles(result.image).map(\.core)
            if next == cores { return result }
            cores = next
        }
        preconditionFailure("Boundaries did not settle")
    }

    static func seams() -> [() -> Self] {
        [
            { seams("seam-a", offsets: [-12, -8, -4, 0, 4, 8, 12]) },
            { seams("seam-b", offsets: [-10, -6, -2, 2, 6, 10, 14]) },
            { tallSeams() }
        ]
    }

    static func fonts() -> [() -> Self] {
        ["Helvetica", "Menlo-Regular", "CourierNewPSMT", "TimesNewRomanPSMT", "PingFangTC-Regular",
         "STSongti-TC-Regular", "HelveticaNeue-Light", "AvenirNext-UltraLight"].map { font in
            { draw("font-" + font, width: 2000, font: font, page()) }
        }
    }
}

private final class Progress: @unchecked Sendable {
    private var steps: [(Int, Int)] = []
    func add(_ region: Int, _ total: Int) { steps.append((region, total)) }
    func isComplete(_ total: Int) -> Bool {
        steps.map(\.0) == Array(0..<total).map { $0 + 1 } && steps.allSatisfy { $0.1 == total }
    }
}

private struct LayoutScore {
    var ink = 0, covered = 0, partial = 0, missed = 0, exact = 0, repeated = 0, extraBoxes = 0

    init(_ targets: [LayoutFixture.Target], regions: [PrivacyScan.Finding], text: String) {
        for target in targets {
            // Ink means one box of any category hides every glyph. Typographic bounds also
            // include descender space, so a partial box can still hide a value completely.
            if regions.contains(where: { $0.rect.contains(target.ink) }) { ink += 1 }
            // Covered means one box of the right category encloses the typographic bounds.
            if regions.contains(where: { $0.category == target.category && $0.rect.contains(target.rect) }) { covered += 1 }
            else if regions.contains(where: { $0.rect.intersects(target.rect) }) { partial += 1 }
            else { missed += 1 }
            let count = text.components(separatedBy: target.value).count - 1
            exact += min(count, 1)
            repeated += max(0, count - 1)
            let centre = CGPoint(x: target.rect.midX, y: target.rect.midY)
            extraBoxes += max(0, regions.filter { $0.category == target.category && $0.rect.contains(centre) }.count - 1)
        }
    }

    var summary: String {
        "ink \(ink) covered \(covered) partial \(partial) missed \(missed) exact \(exact) repeated \(repeated) extra-boxes \(extraBoxes)"
    }
}

@MainActor func checkLayoutVision(detect: Bool) throws {
    let groups: [(String, [() -> LayoutFixture])] = [
        ("--columns", LayoutFixture.columns()), ("--wide", LayoutFixture.wide()), ("--seams", LayoutFixture.seams()), ("--fonts", LayoutFixture.fonts())
    ]
    let chosen = groups.filter { CommandLine.arguments.contains($0.0) }
    for make in (chosen.isEmpty ? groups : chosen).flatMap(\.1) {
        try autoreleasepool {
            let fixture = make()
            let image = fixture.image
            func regions(_ scan: PrivacyScan) -> [PrivacyScan.Finding] { detect ? scan.findings : scan.textRegions }
            func report(_ label: String, _ scan: PrivacyScan) {
                for category in [PrivacyScan.Category.email, .ip] {
                    let targets = fixture.targets.filter { $0.category == category }
                    print(label, fixture.name, category.rawValue, targets.count,
                          LayoutScore(targets, regions: regions(scan), text: scan.text).summary)
                }
                let seam = fixture.targets.filter(\.seam)
                if !seam.isEmpty {
                    print(label, fixture.name, "boundary", seam.count,
                          LayoutScore(seam, regions: regions(scan), text: scan.text).summary)
                }
            }

            let whole = try PrivacyScan.read(image, detect: detect, deferDense: true)
            var samples = [Int]()
            var first: PrivacyScan?
            for _ in 0..<(CommandLine.arguments.contains("--repeat") ? 3 : 1) {
                let start = DispatchTime.now().uptimeNanoseconds
                let progress = Progress()
                let control = ScanControl { progress.add($0, $1) }
                let scan = try PrivacyScan.read(image, detect: detect, control: control)
                precondition(progress.isComplete(whole.pendingTiles.count))
                samples.append(Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000))
                if let first {
                    precondition(first.text == scan.text && regions(first).map(\.rect) == regions(scan).map(\.rect)
                                 && regions(first).map(\.category) == regions(scan).map(\.category))
                } else { first = scan }
            }
            let scan = first!

            // The extra pass may only add. It must keep every line, in order, and every box.
            precondition(scan.pendingTiles.isEmpty)
            for old in regions(whole) {
                precondition(regions(scan).contains { $0.category == old.category && $0.rect == old.rect })
            }
            var output = scan.text.split(separator: "\n")[...]
            for line in whole.text.split(separator: "\n") {
                guard let index = output.firstIndex(of: line) else { preconditionFailure("Lost OCR line") }
                output = output[output.index(after: index)...]
            }

            // A row on a boundary must not lose its box, and a region must not vanish as a block.
            let hidden = fixture.targets.map { target in regions(scan).contains { $0.rect.contains(target.ink) } }
            for (target, hidden) in zip(fixture.targets, hidden) where target.seam {
                precondition(hidden, "Lost box on a tile boundary: \(target.value)")
            }
            for tile in whole.pendingTiles {
                let inside = zip(fixture.targets, hidden).filter {
                    tile.core.contains(Int($0.0.rect.midY)) && tile.crop.contains($0.0.rect)
                }
                precondition(inside.isEmpty || inside.contains { $0.1 }, "No candidates in region \(tile.core)")
            }

            // Reading order of exactly recognized emails: changes of column, and steps back up a column.
            let order = fixture.targets.filter { $0.category == .email }.compactMap { target in
                scan.text.range(of: target.value).map { ($0.lowerBound, target) }
            }.sorted { $0.0 < $1.0 }.map(\.1)
            let switches = zip(order, order.dropFirst()).filter { $0.column != $1.column }.count
            var last: [Int: CGFloat] = [:]
            var backward = 0
            for target in order {
                if let y = last[target.column], target.rect.minY < y { backward += 1 }
                last[target.column] = target.rect.minY
            }

            let signature = scan.text + regions(scan).map { "\($0.category.rawValue)\($0.rect)" }.joined()
            let digest = SHA256.hash(data: Data(signature.utf8)).map { String(format: "%02x", $0) }.joined()
            report("WHOLE", whole)
            report("FULL", scan)
            if CommandLine.arguments.contains("--details") {
                // Synthetic values only. Shows whether text was misread or its box was lost.
                // Only values with visible glyphs outside every box are listed.
                let lines = scan.text.components(separatedBy: "\n")
                for target in fixture.targets where !regions(scan).contains(where: {
                    $0.rect.contains(target.ink)
                }) {
                    let near = regions(scan).filter { $0.rect.intersects(target.rect) }.map { "\($0.category.rawValue)\($0.rect)" }
                    let other = fixture.targets.first {
                        $0.row == target.row && $0.column == target.column && $0.category != target.category
                    }
                    let read = lines.filter { line in line.contains(target.value) || other.map { line.contains($0.value) } == true }
                    print("GAP", fixture.name, target.value, target.rect, "seam", target.seam, "near", near, "read", read)
                }
            }
            print("LAYOUT", fixture.name, "smart", detect, image.width, image.height, "tiles", whole.pendingTiles.count,
                  "candidates", regions(whole).count, regions(scan).count, "order", order.count,
                  "switches", switches, "backward", backward, digest, "ms", samples)
        }
    }
}
