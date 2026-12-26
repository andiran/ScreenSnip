import AppKit

@MainActor enum PNGClipboard {
    static func write(_ data: Data, to board: NSPasteboard = .general) throws {
        let item = NSPasteboardItem()
        guard item.setData(data, forType: .png) else { throw ImageError.encoding }
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]) else { throw ImageError.encoding }
    }
}

@MainActor final class PinnedImages {
    private(set) var panels: [PinnedPanel] = []

    func pin(_ image: CGImage) {
        let panel = PinnedPanel(image: image)
        panel.onClose = { [weak self] closed in self?.panels.removeAll { $0 === closed } }
        let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
        if let frame {
            let offset = CGFloat(panels.count % 6) * 24
            panel.setFrameOrigin(CGPoint(x: min(frame.maxX - panel.frame.width, frame.midX - panel.frame.width / 2 + offset),
                                         y: max(frame.minY, frame.midY - panel.frame.height / 2 - offset)))
        }
        panels.append(panel)
        panel.orderFrontRegardless()
    }

    func closeAll() { for panel in panels { panel.close() } }
    func enableInteraction() { for panel in panels { panel.ignoresMouseEvents = false } }
}

private final class PinView: NSImageView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event) }
        else { window?.performDrag(with: event) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let pin = window as? PinnedPanel else { return }
        NSMenu.popUpContextMenu(pin.actions(), with: event, for: self)
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        let step = event.hasPreciseScrollingDeltas ? 0.003 : 0.08
        (window as? PinnedPanel)?.zoom(by: exp(max(-0.25, min(0.25, event.scrollingDeltaY * step))))
    }

    override func magnify(with event: NSEvent) {
        (window as? PinnedPanel)?.zoom(by: 1 + event.magnification)
    }
}

final class PinnedPanel: NSPanel {
    private let snapshot: CGImage
    var onClose: ((PinnedPanel) -> Void)?

    init(image: CGImage) {
        snapshot = image
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let available = screen?.visibleFrame.size ?? CGSize(width: 1024, height: 768)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = min(1 / (screen?.backingScaleFactor ?? 1), available.width * 0.55 / w, available.height * 0.6 / h)
        let size = CGSize(width: max(64, w * scale), height: max(48, h * scale))
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PinView(frame: CGRect(origin: .zero, size: size))
        view.image = NSImage(cgImage: image, size: CGSize(width: w, height: h))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.toolTip = L.text("拖曳移動、捲動縮放、按右鍵複製或關閉", "Drag to move, scroll to zoom, right-click to copy or close")
        contentView = view
    }

    override func close() {
        super.close()
        onClose?(self)
        onClose = nil
    }

    func zoom(by factor: CGFloat) {
        guard let bounds = screen?.visibleFrame else { return }
        let maximum = min(bounds.width / frame.width, bounds.height / frame.height)
        let minimum = min(maximum, max(32 / frame.width, 32 / frame.height))
        let scale = min(maximum, max(minimum, factor))
        let w = frame.width * scale, h = frame.height * scale
        let x = max(bounds.minX, min(bounds.maxX - w, frame.midX - w / 2))
        let y = max(bounds.minY, min(bounds.maxY - h, frame.midY - h / 2))
        setFrame(CGRect(x: x, y: y, width: w, height: h), display: true)
    }

    func actions() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        _ = add(L.copyImage, #selector(copyPin))
        _ = add(L.larger, #selector(increase))
        _ = add(L.smaller, #selector(decrease))
        let opacity = NSMenu()
        for percent in [100, 80, 60, 40, 20] {
            let item = opacity.addItem(withTitle: "\(percent)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = Int((alphaValue * 100).rounded()) == percent ? .on : .off
        }
        menu.addItem(withTitle: L.text("不透明度", "Opacity"), action: nil, keyEquivalent: "").submenu = opacity
        _ = add(L.text("點擊穿透（從選單列恢復）", "Click Through (restore in menu bar)"), #selector(passThrough))
        menu.addItem(.separator())
        _ = add(L.close, #selector(closePin))
        return menu
    }

    @objc private func copyPin() {
        do { try PNGClipboard.write(RedactionImage(snapshot).pngData()) }
        catch { NSSound.beep() }
    }
    @objc private func increase() { zoom(by: 1.25) }
    @objc private func decrease() { zoom(by: 0.8) }
    @objc private func setOpacity(_ sender: NSMenuItem) { alphaValue = CGFloat(sender.tag) / 100 }
    @objc private func passThrough() { ignoresMouseEvents = true }
    @objc private func closePin() { close() }
}
