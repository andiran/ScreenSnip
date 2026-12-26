import AppKit

// Nonactivating so the user can open a menu or hover a control during the delay.
@MainActor final class CaptureCountdown: NSObject {
    private var task: Task<Void, Never>?
    private var panel: NSPanel?
    private var completion: ((Bool) -> Void)?

    func start(seconds: Int, completion: @escaping (Bool) -> Void) {
        guard seconds > 0 else { completion(true); return }
        self.completion = completion
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 184, height: 52),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        panel.contentView = bg
        let label = NSTextField(labelWithString: String(seconds))
        label.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        let icon = NSImageView(image: NSImage(systemSymbolName: "timer", accessibilityDescription: L.delay) ?? NSImage())
        let cancel = NSButton(title: L.cancel, target: self, action: #selector(stop))
        let row = NSStackView(views: [icon, label, cancel])
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(row)
        NSLayoutConstraint.activate([row.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
                                     row.centerYAnchor.constraint(equalTo: bg.centerYAnchor)])
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: frame.midX - 92, y: frame.maxY - 72))
        }
        self.panel = panel
        panel.orderFrontRegardless()
        task = Task { [weak self] in
            for remaining in (1...seconds).reversed() {
                label.stringValue = String(remaining)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            self?.finish(true)
        }
    }

    @objc func stop() { finish(false) }

    private func finish(_ proceed: Bool) {
        task?.cancel()
        task = nil
        panel?.orderOut(nil)
        panel = nil
        let callback = completion
        completion = nil
        callback?(proceed)
    }
}
