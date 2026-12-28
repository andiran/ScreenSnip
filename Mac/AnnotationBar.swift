import AppKit

@MainActor final class AnnotationBar: NSObject {
    let view = NSStackView()
    private let picker = NSPopUpButton()
    private let color = NSColorWell()
    private let palette = NSPopUpButton()
    private let sample = NSButton()
    var onSample: (() -> Void)?
    private let weight = NSPopUpButton()
    private let delete = NSButton()
    private let widths: [CGFloat] = [1, 2, 4, 6, 8, 12, 16, 24]
    var onTool: ((EditorTool) -> Void)?
    var onStyle: ((Ink) -> Void)?
    var onDelete: (() -> Void)?

    override init() {
        super.init()
        picker.target = self
        picker.action = #selector(choose)
        palette.target = self
        palette.action = #selector(preset)
        sample.bezelStyle = .rounded
        sample.image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: nil)
        sample.imagePosition = .imageOnly
        sample.target = self
        sample.action = #selector(pick)
        palette.isHidden = true
        sample.isHidden = true
        color.colorWellStyle = .minimal
        color.isContinuous = false
        color.widthAnchor.constraint(equalToConstant: 36).isActive = true
        for control in [color, weight] as [NSControl] {
            control.target = self
            control.action = #selector(styleChanged)
        }
        weight.addItems(withTitles: widths.map { "\(Int($0)) px" })
        delete.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        delete.bezelStyle = .rounded
        delete.imagePosition = .imageOnly
        delete.target = self
        delete.action = #selector(deleteMark)
        view.orientation = .horizontal
        view.alignment = .centerY
        view.spacing = 8
        for item in [picker, palette, color, sample, weight, delete] as [NSView] {
            view.addArrangedSubview(item)
        }
        refreshLanguage()
        setInk(.standard)
    }

    func refreshLanguage() {
        let oldIndex = palette.indexOfSelectedItem
        palette.removeAllItems()
        let names = InterfaceLanguage.current() == .english
            ? ["Black", "White", "Gray", "Red", "Yellow", "Green", "Blue"]
            : ["黑色", "白色", "灰色", "紅色", "黃色", "綠色", "藍色"]
        for (index, value) in MaskColor.palette.enumerated() {
            palette.addItem(withTitle: names[index])
            let ink = value.ink
            palette.lastItem?.image = NSImage(size: CGSize(width: 14, height: 14), flipped: false) { rect in
                let swatch = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1).setFill()
                swatch.fill()
                NSColor.gray.setStroke()
                swatch.stroke()
                return true
            }
        }
        palette.addItem(withTitle: L.text("自訂", "Custom"))
        palette.selectItem(at: max(0, oldIndex))
        palette.setAccessibilityLabel(L.solid)
        sample.toolTip = L.text("從圖片取色", "Sample from image")
        sample.setAccessibilityLabel(sample.toolTip)
        let selected = picker.indexOfSelectedItem
        picker.removeAllItems()
        picker.setAccessibilityLabel(L.tools)
        for tool in EditorTool.allCases {
            picker.addItem(withTitle: tool.label)
            picker.lastItem?.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil)
            picker.lastItem?.toolTip = tool.key.uppercased()
        }
        picker.selectItem(at: max(0, selected))
        color.setAccessibilityLabel(L.text("顏色", "Color"))
        weight.setAccessibilityLabel(L.text("粗細", "Weight"))
        delete.toolTip = L.text("刪除標註 (Delete)", "Delete mark (Delete)")
        delete.setAccessibilityLabel(delete.toolTip)
    }

    func update(tool: EditorTool, editable: Bool, selected: Bool) {
        picker.selectItem(at: EditorTool.allCases.firstIndex(of: tool) ?? 0)
        picker.isEnabled = editable
        let solid = tool == .solid
        let styling = EditorTool.drawing.contains(tool) && (selected || tool != .select)
        palette.isHidden = !solid
        sample.isHidden = !solid
        color.isHidden = !solid && !styling
        delete.isHidden = !selected || !styling
        delete.isEnabled = editable && selected
        weight.isHidden = !styling
        palette.isEnabled = editable
        sample.isEnabled = editable
        color.isEnabled = editable && (solid || styling)
        weight.isEnabled = editable && styling
        if !color.isEnabled { color.deactivate() }
    }

    func setInk(_ ink: Ink) {
        let mask = MaskColor(ink: ink)
        palette.selectItem(at: MaskColor.palette.firstIndex(of: mask) ?? MaskColor.palette.count)
        color.toolTip = mask.hex
        color.color = NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1)
        weight.selectItem(at: widths.firstIndex(of: ink.width) ?? 2)
    }

    @objc private func pick() { onSample?() }

    @objc private func preset() {
        let index = palette.indexOfSelectedItem
        if MaskColor.palette.indices.contains(index) {
            onStyle?(MaskColor.palette[index].ink)
        } else {
            NSColorPanel.shared.showsAlpha = false
            color.activate(true)
            NSColorPanel.shared.orderFront(nil)
        }
    }

    @objc private func choose() {
        guard EditorTool.allCases.indices.contains(picker.indexOfSelectedItem) else { return }
        onTool?(EditorTool.allCases[picker.indexOfSelectedItem])
    }

    @objc private func styleChanged() {
        guard let rgb = color.color.usingColorSpace(.sRGB), widths.indices.contains(weight.indexOfSelectedItem) else { return }
        onStyle?(Ink(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent,
                     width: widths[weight.indexOfSelectedItem]))
    }

    @objc private func deleteMark() { onDelete?() }
}

final class EditorWindow: NSWindow {
    var onShortcut: ((String) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           attachedSheet == nil, !(firstResponder is NSTextView),
           let key = event.charactersIgnoringModifiers?.lowercased(), onShortcut?(key) == true {
            return
        }
        super.sendEvent(event)
    }
}
