import AppKit

final class ImageCanvas: NSView {
    static let backdrop = NSColor(srgbRed: 0.92, green: 0.93, blue: 0.94, alpha: 1)
    private(set) var zoom: CGFloat = 1
    private var displaySize = CGSize.zero

    func resize(to viewport: CGSize, mode: CanvasScale) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        let previous = imageRect
        let center = CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        if let image {
            let dimensions = CGSize(width: image.width, height: image.height)
            (displaySize, zoom) = mode.layout(image: dimensions, viewport: viewport)
        } else {
            displaySize = .zero
            zoom = 1
        }
        let size = CGSize(width: max(viewport.width, displaySize.width),
                          height: max(viewport.height, displaySize.height))
        // Refreshing pixels after a mask must not cancel the next drag.
        if tool == .solid, anchor != nil, previous.size == displaySize, bounds.size == size { return }
        clearSelection()
        setFrameSize(size)
        if !previous.isEmpty {
            let x = (center.x - previous.minX) / previous.width
            let y = (center.y - previous.minY) / previous.height
            scroll(CGPoint(x: imageRect.minX + x * imageRect.width - viewport.width / 2,
                           y: imageRect.minY + y * imageRect.height - viewport.height / 2))
        }
    }

    var onDrop: ((NSPasteboard) -> Bool)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingSourceOperationMask.contains(.copy) && ImageInput.accepts(sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender.draggingPasteboard) ?? false
    }

    var image: CGImage? {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    var tool: EditorTool = .solid {
        didSet {
            clearSelection()
            if tool != .select { selectedID = nil }
            window?.invalidateCursorRects(for: self)
        }
    }
    var sampling = false
    var onSample: ((CGPoint) -> Void)?
    var ink = Ink.standard
    var annotations: [Annotation] = [] {
        didSet {
            if selectedID != nil && selected == nil { selectedID = nil }
            needsDisplay = true
        }
    }
    var selectedID: UUID? {
        didSet {
            needsDisplay = true
            onSelect?(selected)
        }
    }
    var selected: Annotation? { annotations.first { $0.id == selectedID } }
    var onSelect: ((Annotation?) -> Void)?
    var onCommit: ((Annotation) -> Void)?
    var onText: ((Annotation) -> Void)?
    var nextNumber = 1
    private var draft: Annotation?
    private var moving: Annotation?
    var onSelection: ((CGRect) -> Void)?
    private var anchor: CGPoint?
    var magnification = 4
    private var pointer = CGPoint.zero
    private var selection: CGRect?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var imageRect: CGRect {
        let size = displaySize
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        if image != nil { addCursorRect(imageRect, cursor: tool == .select ? .arrow : .crosshair) }
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.backdrop.setFill()
        dirtyRect.fill()

        guard let image else { return }

        NSImage(cgImage: image, size: .zero).draw(
            in: imageRect, from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: nil
        )
        if let context = NSGraphicsContext.current?.cgContext {
            drawMarks(in: context, image: image)
        }
        if let selection {
            NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
            NSBezierPath(rect: selection).fill()
            NSColor.white.setStroke()
            let outline = NSBezierPath(rect: selection)
            outline.lineWidth = 1.5
            outline.stroke()
            drawLoupe(at: pointer, image: image, rect: selection)
        }
    }

    private func drawMarks(in context: CGContext, image: CGImage) {
        let frame = imageRect
        guard !frame.isEmpty else { return }
        let sx = frame.width / CGFloat(image.width), sy = frame.height / CGFloat(image.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        context.translateBy(x: frame.minX, y: frame.minY)
        context.scaleBy(x: sx, y: sy)
        for mark in annotations {
            if mark.id == moving?.id, let draft { draft.draw(in: context) }
            else { mark.draw(in: context) }
        }
        if moving == nil { draft?.draw(in: context) }
        if let selected, draft == nil {
            let box = selected.bounds.insetBy(dx: -4 / sx, dy: -4 / sy)
            context.setLineWidth(2 / sx)
            context.setStrokeColor(NSColor.white.cgColor)
            context.stroke(box)
            context.setLineWidth(1.5 / sx)
            context.setLineDash(phase: 0, lengths: [5 / sx, 3 / sx])
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.stroke(box)
        }
    }

    private func pixel(_ point: CGPoint, image: CGImage) -> CGPoint {
        let frame = imageRect
        let sx = CGFloat(image.width) / frame.width
        let sy = CGFloat(image.height) / frame.height
        return CGPoint(x: min(frame.width, max(0, point.x - frame.minX)) * sx,
                       y: min(frame.height, max(0, point.y - frame.minY)) * sy)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        begin(at: convert(event.locationInWindow, from: nil), clicks: event.clickCount)
    }

    func begin(at point: CGPoint, clicks: Int) {
        clearSelection()
        guard imageRect.contains(point), let image else { selectedID = nil; return }
        let p = pixel(point, image: image)
        if sampling { sampling = false; onSample?(p); return }
        switch tool {
        case .select:
            let tolerance = 5 * CGFloat(image.width) / imageRect.width
            let hit = annotations.last { $0.hits(p, tolerance: tolerance) }
            selectedID = hit?.id
            guard let hit else { return }
            if clicks == 2 && hit.kind == .text { onText?(hit); return }
            moving = hit
        case .mark(let kind):
            selectedID = nil
            let mark = Annotation(kind, ink: ink, at: p, text: kind == .number ? String(nextNumber) : "")
            if kind == .text { onText?(mark); return }
            if kind == .number { onCommit?(mark); return }
            draft = mark
        default: break
        }
        anchor = point
    }

    override func mouseDragged(with event: NSEvent) {
        autoscroll(with: event)
        change(at: convert(event.locationInWindow, from: nil))
    }

    func change(at point: CGPoint) {
        guard let anchor, let image else { return }
        let p = pixel(point, image: image)
        if let moving {
            let origin = pixel(anchor, image: image)
            let shifted = moving.translated(x: p.x - origin.x, y: p.y - origin.y)
            let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            if shifted.bounds.intersects(extent) { draft = shifted }
        } else if draft != nil {
            draft?.extend(to: p)
        } else {
            updateSelection(at: point)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        finish(at: convert(event.locationInWindow, from: nil))
    }

    func finish(at point: CGPoint) {
        guard let anchor else { return }
        change(at: point)
        defer { clearSelection() }
        if let draft {
            if moving != nil {
                if draft != moving { onCommit?(draft) }
            } else {
                let dx = abs(point.x - anchor.x), dy = abs(point.y - anchor.y)
                if draft.kind == .rectangle || draft.kind == .ellipse {
                    guard dx >= 2 && dy >= 2 else { return }
                }
                if draft.kind == .arrow && hypot(dx, dy) < 2 { return }
                if !draft.bounds.isEmpty { onCommit?(draft) }
            }
            return
        }
        guard let selection, selection.width >= 2, selection.height >= 2, let image else { return }
        let pixels = CanvasGeometry.pixels(for: selection, frame: imageRect,
                                           image: CGSize(width: image.width, height: image.height))
        if !pixels.isEmpty { onSelection?(pixels) }
    }

    override func cancelOperation(_ sender: Any?) {
        clearSelection()
        selectedID = nil
    }

    private func updateSelection(at point: CGPoint) {
        guard let anchor else { return }
        let frame = imageRect
        let end = CGPoint(x: min(max(point.x, frame.minX), frame.maxX),
                          y: min(max(point.y, frame.minY), frame.maxY))
        pointer = end
        selection = CGRect(x: min(anchor.x, end.x), y: min(anchor.y, end.y),
                           width: abs(anchor.x - end.x), height: abs(anchor.y - end.y))
        needsDisplay = true
    }

    private func clearSelection() {
        draft = nil
        moving = nil
        anchor = nil
        selection = nil
        needsDisplay = true
    }
}

extension ImageCanvas {
    private func drawLoupe(at point: CGPoint, image: CGImage, rect: CGRect) {
        let pixels = CanvasGeometry.pixels(for: rect, frame: imageRect,
            image: CGSize(width: image.width, height: image.height))
        SelectionLoupe.draw(at: point, pixels: pixels, visible: visibleRect, magnification: magnification) { ctx in
            NSImage(cgImage: image, size: .zero).draw(in: imageRect, from: .zero, operation: .sourceOver,
                fraction: 1, respectFlipped: true, hints: nil)
            drawMarks(in: ctx, image: image)
        }
    }
}

@MainActor enum SelectionLoupe {
    static func draw(at point: CGPoint, pixels: CGRect, visible: CGRect, magnification: Int,
                     render: (CGContext) -> Void) {
        let text = "\(Int(pixels.width)) × \(Int(pixels.height)) px" as NSString
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let size = text.size(withAttributes: [.font: font])
        let height: CGFloat = magnification == 0 ? 26 : 124
        let width = max(132, size.width + 20)
        let x = point.x + width + 20 > visible.maxX ? point.x - width - 16 : point.x + 16
        let y = point.y + height + 20 > visible.maxY ? point.y - height - 16 : point.y + 16
        let box = CGRect(x: max(x, visible.minX), y: max(y, visible.minY), width: width, height: height)
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
        text.draw(at: CGPoint(x: box.midX-size.width/2, y: box.maxY-21),
                  withAttributes: [.font: font, .foregroundColor: NSColor.white])
        guard magnification > 0, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let lens = CGRect(x: box.minX+4, y: box.minY+4, width: width-8, height: 94)
        ctx.saveGState()
        ctx.clip(to: lens)
        ctx.translateBy(x: lens.midX, y: lens.midY)
        ctx.scaleBy(x: CGFloat(magnification), y: CGFloat(magnification))
        ctx.translateBy(x: -point.x, y: -point.y)
        ctx.interpolationQuality = .none
        render(ctx)
        ctx.restoreGState()
        NSColor.systemRed.setFill()
        CGRect(x: lens.midX-9, y: lens.midY, width: 19, height: 1).fill()
        CGRect(x: lens.midX, y: lens.midY-9, width: 1, height: 19).fill()
    }
}
