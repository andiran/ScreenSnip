import CoreGraphics
import CoreText
import Foundation

struct Ink: Equatable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var width: CGFloat

    static let standard = Ink(red: 0.94, green: 0.16, blue: 0.16, width: 4)
    var color: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

// Geometry is always in original pixels, with the origin at the upper left.
struct Annotation: Equatable, Identifiable {
    enum Kind: CaseIterable { case arrow, rectangle, ellipse, text, number, pen, highlighter }
    let id = UUID()
    let kind: Kind
    var ink: Ink
    var points: [CGPoint]
    var text: String
    private var cropClip: CGRect?
    private var cutouts: [CGRect] = []

    init(_ kind: Kind, ink: Ink, at start: CGPoint, text: String = "") {
        self.kind = kind
        self.ink = ink
        self.points = [start]
        self.text = text
    }

    mutating func extend(to point: CGPoint) {
        if kind == .pen || kind == .highlighter {
            if point != points.last { points.append(point) }
        } else if points.count == 1 {
            points.append(point)
        } else {
            points[1] = point
        }
    }

    func translated(x: CGFloat, y: CGFloat) -> Self {
        var result = self
        result.points = points.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        result.cropClip = cropClip?.offsetBy(dx: x, dy: y)
        result.cutouts = cutouts.map { $0.offsetBy(dx: x, dy: y) }
        return result
    }

    func cropped(to area: CGRect) -> Self? {
        guard bounds.intersects(area) else { return nil }
        var result = self
        result.cropClip = cropClip?.intersection(area) ?? area
        return result.translated(x: -area.minX, y: -area.minY)
    }

    // A later pixel edit replaces the covered portion, even if this mark moves.
    mutating func exclude(_ area: CGRect) {
        if bounds.intersects(area) { cutouts.append(area) }
    }

    private var stroke: CGFloat { kind == .highlighter ? ink.width * 5 : ink.width }
    private var start: CGPoint { points[0] }
    private var end: CGPoint { points.last! }
    private var frame: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    private var path: CGPath {
        let path = CGMutablePath()
        switch kind {
        case .rectangle: path.addRect(frame)
        case .ellipse: path.addEllipse(in: frame)
        case .arrow:
            let dx = end.x - start.x, dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > 0 else { break }
            let head = min(length * 0.45, stroke * 4.5)
            let x = head * dx / length, y = head * dy / length
            path.move(to: start)
            path.addLine(to: end)
            path.move(to: CGPoint(x: end.x - x + y * 0.55, y: end.y - y - x * 0.55))
            path.addLine(to: end)
            path.addLine(to: CGPoint(x: end.x - x - y * 0.55, y: end.y - y + x * 0.55))
        case .pen, .highlighter:
            path.addLines(between: points)
            if points.count == 1 { path.addLine(to: start) }
        case .text, .number: break
        }
        return path
    }

    private var caption: (line: CTLine, box: CGRect, baseline: CGPoint) {
        let badge = kind == .number
        let size = 12 + ink.width * (badge ? 2 : 3)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let dark = ink.red * 0.299 + ink.green * 0.587 + ink.blue * 0.114 < 0.58
        let color = badge ? CGColor(gray: dark ? 1 : 0, alpha: 1) : ink.color
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let height = ascent + descent
        let radius = max(size * 0.88, w * 0.5 + 5)
        let box = badge ? CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
                        : CGRect(origin: start, size: CGSize(width: w, height: height))
        return (line, box, CGPoint(x: box.midX - w / 2, y: box.midY + (ascent - descent) / 2))
    }

    var bounds: CGRect {
        let rect = kind == .text || kind == .number ? caption.box :
            path.boundingBoxOfPath.insetBy(dx: -stroke / 2, dy: -stroke / 2)
        return cropClip.map { rect.intersection($0) } ?? rect
    }

    func hits(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        guard cropClip?.contains(point) != false, !cutouts.contains(where: { $0.contains(point) }) else { return false }
        if kind == .number || kind == .text {
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
        return path.copy(strokingWithWidth: stroke + 2 * tolerance, lineCap: .round, lineJoin: .round,
                         miterLimit: 1).contains(point)
    }

    // Both the canvas and the flattened export use the same top-left coordinate system.
    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if let cropClip { context.clip(to: cropClip) }
        for rect in cutouts {
            context.addRect(context.boundingBoxOfClipPath)
            context.addRect(rect)
            context.clip(using: .evenOdd)
        }
        if kind == .text || kind == .number {
            let label = caption
            if kind == .number {
                context.setFillColor(ink.color)
                context.fillEllipse(in: label.box)
            }
            context.translateBy(x: label.baseline.x, y: label.baseline.y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(label.line, context)
        } else {
            context.setStrokeColor(ink.color)
            context.setLineWidth(stroke)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if kind == .highlighter { context.setAlpha(0.38) }
            context.addPath(path)
            context.strokePath()
        }
    }
}
