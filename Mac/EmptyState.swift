import AppKit

@MainActor final class EmptyState {
    let view = NSStackView()
    private let heading = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let open = NSButton()
    private let paste = NSButton()

    func install(on canvas: NSView, target: AnyObject, openAction: Selector, pasteAction: Selector) {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 42, weight: .regular)
        icon.contentTintColor = .systemBlue
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        heading.textColor = .darkGray
        detail.textColor = .darkGray
        open.target = target
        open.action = openAction
        paste.target = target
        paste.action = pasteAction
        for control in [open, paste] {
            control.bezelStyle = .rounded
            control.controlSize = .large
        }
        let actions = NSStackView(views: [open, paste])
        actions.spacing = 12
        view.orientation = .vertical
        view.alignment = .centerX
        view.spacing = 12
        for item in [icon, heading, detail, actions] as [NSView] { view.addArrangedSubview(item) }
        view.setCustomSpacing(20, after: detail)
        view.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(view)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            view.centerYAnchor.constraint(equalTo: canvas.centerYAnchor)
        ])
        refresh()
    }

    func refresh(loading: Bool = false) {
        heading.stringValue = loading ? L.loading : L.empty
        detail.stringValue = L.formats
        open.title = L.openImage + "  ⌘O"
        paste.title = L.paste + "  ⌘V"
        open.isEnabled = !loading
        paste.isEnabled = !loading
    }
}
