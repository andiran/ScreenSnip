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
        clearSelection()
        setFrameSize(CGSize(width: max(viewport.width, displaySize.width),
                            height: max(viewport.height, displaySize.height)))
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
