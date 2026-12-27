import AppKit

struct DocumentViewState {
    var tool: EditorTool = .solid
    var scale: CanvasScale = .width
    var origin: CGPoint = .zero
    var selection: UUID?
}

final class DocumentWorkspace {
    private(set) var documents: [RedactionImage] = []
    private var states: [DocumentViewState] = []
    private(set) var active = 0
    private(set) var selected = IndexSet()
    private var anchor = 0
    private func resetSelection() {
        anchor = active
        selected = documents.isEmpty ? IndexSet() : IndexSet(integer: active)
    }

    var current: RedactionImage? { documents.indices.contains(active) ? documents[active] : nil }

    func append(_ document: RedactionImage, leaving state: DocumentViewState) {
        if current != nil { states[active] = state }
        documents.append(document)
        states.append(DocumentViewState())
        active = documents.count - 1
        resetSelection()
    }

    func select(_ index: Int, leaving state: DocumentViewState,
                modifiers: NSEvent.ModifierFlags = [], preserveGroup: Bool = false) -> DocumentViewState {
        states[active] = state
        if preserveGroup && selected.contains(index) {
            active = index
        } else if modifiers.contains(.shift) {
            let range = IndexSet(integersIn: min(anchor,index)...max(anchor,index))
            selected = modifiers.contains(.command) ? selected.union(range) : range
            active = index
        } else if modifiers.contains(.command) {
            if selected.contains(index) {
                if selected.count > 1 {
                    selected.remove(index)
                    if active == index { active = selected.first! }
                }
            } else {
                selected.insert(index)
                active = index
            }
            anchor = active
        } else {
            active = index
            resetSelection()
        }
        return states[active]
    }

    func removeCurrent() -> DocumentViewState? {
        remove(IndexSet(integer: active))
    }

    func remove(_ indices: IndexSet) -> DocumentViewState? {
        guard current != nil else { return nil }
        // Prefer the next survivor, falling back to the previous one at the end.
        let position = active - indices.count(in: 0..<active)
        for index in indices.reversed() {
            documents.remove(at: index)
            states.remove(at: index)
        }
        active = max(0, min(position, documents.count - 1))
        resetSelection()
        return states.isEmpty ? nil : states[active]
    }

    func clear() {
        documents.removeAll()
        states.removeAll()
        active = 0
        resetSelection()
    }

    // Budget retained undo pixels across documents. Never discard an open image.
    @discardableResult
    func trimUndo(limit: Int = 256 * 1024 * 1024) -> Int {
        var total = documents.reduce(0) { $0 + $1.historyBytes }
        var removed = 0
        while total > max(0, limit),
              let oldest = documents.filter({ $0.historyBytes > 0 }).min(by: { $0.oldestUndo < $1.oldestUndo }) {
            total -= oldest.evictUndo()
            removed += 1
        }
        return removed
    }
}

// Draw only visible rows. Never retain unredacted thumbnail copies.
final class DocumentStrip: NSView {
    private let workspace: DocumentWorkspace
    private let strideY: CGFloat = 110
    var select: ((Int, NSEvent.ModifierFlags) -> Void)?
    var close: ((Int) -> Void)?
    var context: ((Int) -> NSMenu?)?
    private var tracking: NSTrackingArea?
    private let closeButton = NSButton()
    private var hovered: Int?
    override var isFlipped: Bool { true }

    init(_ workspace: DocumentWorkspace) {
        self.workspace = workspace
        super.init(frame: .zero)
        closeButton.title = ""
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        closeButton.contentTintColor = .white
        closeButton.wantsLayer = true
        closeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        closeButton.layer?.cornerRadius = 11
        closeButton.target = self
        closeButton.action = #selector(closeHovered)
        closeButton.isHidden = true
        addSubview(closeButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        frame.size = CGSize(width: 144, height: strideY * CGFloat(workspace.documents.count))
        needsDisplay = true
        if workspace.current != nil { scrollToVisible(row(workspace.active)) }
        closeButton.toolTip = L.text("關閉這張圖片", "Close this image")
        closeButton.setAccessibilityLabel(closeButton.toolTip)
        updateHover()
    }

    private func row(_ i: Int) -> CGRect {
        CGRect(x: 0, y: CGFloat(i) * strideY, width: 144, height: strideY)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect,
            .mouseEnteredAndExited, .mouseMoved], owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
        updateHover()
    }

    private func index(at point: CGPoint) -> Int? {
        let i = Int(point.y / strideY)
        return visibleRect.contains(point) && workspace.documents.indices.contains(i) ? i : nil
    }

    private func updateHover() {
        hovered = window.flatMap { index(at: convert($0.mouseLocationOutsideOfEventStream, from: nil)) }
        closeButton.isHidden = hovered == nil
        if let hovered {
            closeButton.frame = CGRect(x: 111, y: row(hovered).minY + 6, width: 22, height: 22)
        }
    }

    override func mouseEntered(with event: NSEvent) { updateHover() }
    override func mouseMoved(with event: NSEvent) { updateHover() }
    override func mouseExited(with event: NSEvent) { updateHover() }
    @objc private func closeHovered() {
        if let hovered { close?(hovered) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let i = index(at: convert(event.locationInWindow, from: nil)) else { return nil }
        return context?(i)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { super.mouseDown(with: event); return }
        if let i = index(at: convert(event.locationInWindow, from: nil)) { select?(i, event.modifierFlags) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for (i, doc) in workspace.documents.enumerated() where dirtyRect.intersects(row(i)) {
            let cell = row(i).insetBy(dx: 5, dy: 3)
            let active = i == workspace.active
            (workspace.selected.contains(i) ? NSColor.controlAccentColor.withAlphaComponent(active ? 0.32 : 0.17) : NSColor.controlBackgroundColor).setFill()
            NSBezierPath(roundedRect: cell, xRadius: 8, yRadius: 8).fill()
            let target = CGRect(x: 12, y: cell.minY + 7, width: 120, height: 68)
            let image = doc.image
            let scale = min(target.width / CGFloat(image.width), target.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width)*scale, height: CGFloat(image.height)*scale)
            let rect = CGRect(x: target.midX-size.width/2, y: target.midY-size.height/2, width: size.width, height: size.height)
            NSImage(cgImage: image, size: .zero).draw(in: rect, from: .zero, operation: .sourceOver,
                                                    fraction: 1, respectFlipped: true, hints: nil)
            context.saveGState()
            context.clip(to: rect)
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: scale, y: scale)
            for mark in doc.annotations { mark.draw(in: context) }
            context.restoreGState()
            let prefix = doc.page.map { "\($0.number)/\($0.count)" } ?? "#\(i+1)"
            let title = prefix + "  \(image.width)×\(image.height)" + (doc.isExported ? "" : " •")
            (title as NSString).draw(at: CGPoint(x: 12,y: cell.maxY-21),
                withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: active ? .semibold : .regular),
                                 .foregroundColor: NSColor.labelColor])
        }
    }
}
