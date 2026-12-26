import AppKit

extension L {
    static var decorate: String { text("美化與分享…", "Style & Share…") }
    static var history: String { text("截圖歷史", "Capture History") }
    static var share: String { text("分享", "Share") }
}

@MainActor final class ExportDialog: NSObject, NSTextFieldDelegate {
    enum Output { case save, copy, share }
    let source: CGImage
    private let alert = NSAlert()
    private let preview = NSImageView()
    private let dimensions = NSTextField(labelWithString: "")
    private let width = NSTextField()
    private let format = NSPopUpButton()
    private let background = NSPopUpButton()
    private let padding = NSPopUpButton()
    private let radius = NSPopUpButton()
    private let quality = NSPopUpButton()
    private let shadow = NSButton(checkboxWithTitle: L.text("陰影", "Shadow"), target: nil, action: nil)
    private let margins = [0, 12, 24, 48, 72, 96, 128, 192, 256]
    private let corners = [0, 4, 8, 12, 16, 24, 32, 48, 64]

    init(_ source: CGImage) {
        self.source = source
        super.init()
        width.stringValue = String(source.width)
        width.delegate = self
        width.widthAnchor.constraint(equalToConstant: 110).isActive = true
        format.addItems(withTitles: PresentationImage.Format.allCases.map(\.rawValue))
        background.addItems(withTitles: [L.text("透明", "Transparent"), L.text("白色", "White"), L.text("深灰", "Charcoal"),
                                         L.text("海洋漸層", "Ocean"), L.text("夕陽漸層", "Sunset"), L.text("紫藤漸層", "Violet")])
        padding.addItems(withTitles: margins.map { "\($0) px" })
        radius.addItems(withTitles: corners.map { "\($0) px" })
        quality.addItems(withTitles: ["60%", "75%", "90%", "100%"])
        quality.selectItem(at: 2)
        for control in [format, background, padding, radius, quality, shadow] as [NSControl] {
            control.target = self
            control.action = #selector(refresh)
        }
        func label(_ value: String) -> NSTextField { NSTextField(labelWithString: value) }
        let grid = NSGridView(views: [
            [label(L.text("儲存格式", "Save as")), format, label(L.text("JPEG 品質", "JPEG quality")), quality],
            [label(L.text("圖片寬度 px", "Width px")), width, label(L.text("留白", "Padding")), padding],
            [label(L.text("背景", "Background")), background, label(L.text("圓角", "Radius")), radius]
        ])
        grid.rowAlignment = .firstBaseline
        grid.columnSpacing = 10
        grid.rowSpacing = 8
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.gray.cgColor
        preview.widthAnchor.constraint(equalToConstant: 490).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 224).isActive = true
        let stack = NSStackView(views: [preview, grid, NSStackView(views: [shadow, dimensions])])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.frame.size = stack.fittingSize
        alert.messageText = L.decorate
        alert.informativeText = L.text("等比例縮放。JPEG 透明處轉白。複製使用 PNG，分享傳送合併後的圖片。",
                                     "Aspect ratio is locked. JPEG uses white for transparency. Copy uses PNG. Share sends the flattened image.")
        alert.accessoryView = stack
        alert.addButton(withTitle: L.text("另存…", "Save As…"))
        alert.addButton(withTitle: L.copy)
        alert.addButton(withTitle: L.share)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        refresh()
    }

    var style: PresentationImage {
        PresentationImage(format: PresentationImage.Format.allCases[format.indexOfSelectedItem],
                          background: PresentationImage.Background.allCases[background.indexOfSelectedItem],
                          width: Int(width.stringValue) ?? 0, padding: margins[padding.indexOfSelectedItem],
                          radius: corners[radius.indexOfSelectedItem], shadow: shadow.state == .on,
                          quality: [0.6, 0.75, 0.9, 1][quality.indexOfSelectedItem])
    }

    func controlTextDidChange(_ obj: Notification) { refresh() }

    @objc private func refresh() {
        let options = style
        quality.isEnabled = options.format == .jpeg
        shadow.isEnabled = options.padding > 0
        if let size = try? options.dimensions(source), let image = try? options.render(source, preview: true) {
            preview.image = NSImage(cgImage: image, size: .zero)
            dimensions.stringValue = "\(Int(size.width)) × \(Int(size.height)) px"
        } else {
            preview.image = nil
            dimensions.stringValue = L.text("請調整寬度或留白（最多 4,800 萬像素）", "Adjust width or padding (48 MP max)")
        }
        for button in alert.buttons.prefix(3) { button.isEnabled = preview.image != nil }
    }

    func run() -> Output? {
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .copy
        case .alertThirdButtonReturn: return .share
        default: return nil
        }
    }
}
