import AppKit

// Render once at output resolution and apply exactly the result the user approved.
@MainActor final class EditPreview: NSObject, NSTextFieldDelegate {
    private let undoBudget: Int
    private let document: RedactionImage
    private let original: CGSize
    private let tool: EditorTool
    private let preview = NSImageView()
    private let viewport = NSScrollView()
    private let actual = NSButton(checkboxWithTitle: "1:1", target: nil, action: nil)
    private var job: DispatchWorkItem?
    private var generation = 0
    private(set) var prepared: RedactionImage?
    private var detail: CGImage?
    private let fields = (0..<4).map { _ in NSTextField() }
    private let color = NSColorWell()
    private let alert = NSAlert()
    private let dimensions = NSTextField(labelWithString: "")

    init(_ document: RedactionImage, area: CGRect, tool: EditorTool, mask: MaskColor, undoBudget: Int = .max) throws {
        self.undoBudget = undoBudget
        self.tool = tool
        original = CGSize(width: document.image.width, height: document.image.height)
        self.document = document
        super.init()
        let ink = mask.ink
        color.color = NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1)
        color.target = self
        color.action = #selector(refresh)
        color.colorWellStyle = .minimal
        let labels = ["X", "Y", L.text("寬", "Width"), L.text("高", "Height")]
        let values = [area.minX, area.minY, area.width, area.height]
        var rows = [[NSView](), [NSView]()]
        for i in fields.indices {
            let field = fields[i]
            // Use ungrouped decimal text so large coordinates round-trip through Int.
            field.stringValue = String(Int(values[i]))
            field.delegate = self
            field.widthAnchor.constraint(equalToConstant: 76).isActive = true
            let step = NSStepper()
            step.tag = i
            step.minValue = i < 2 ? 0 : 1
            step.maxValue = Double(i % 2 == 0 ? original.width : original.height)
            step.integerValue = Int(values[i])
            step.valueWraps = false
            step.target = self
            step.action = #selector(adjust(_:))
            steps.append(step)
            field.setAccessibilityLabel(labels[i])
            rows[i/2] += [NSTextField(labelWithString: labels[i]), field, step]
        }
        let grid = NSGridView(views: rows)
        grid.columnSpacing = 8
        viewport.hasVerticalScroller = true
        viewport.hasHorizontalScroller = true
        viewport.autohidesScrollers = true
        viewport.documentView = preview
        viewport.widthAnchor.constraint(equalToConstant: 440).isActive = true
        viewport.heightAnchor.constraint(equalToConstant: 220).isActive = true
        actual.target = self
        actual.action = #selector(showDetail)
        let footer = NSStackView(views: tool == .solid ? [color,dimensions,actual] : [dimensions,actual])
        let stack = NSStackView(views: [viewport, grid, footer])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.frame.size = stack.fittingSize
        alert.messageText = tool.label + L.text(" · 預覽", " · Preview")
        alert.informativeText = L.text("從左上角起算，以像素調整位置與大小。僅預覽選取區附近。",
                                       "Adjust position and size in pixels from the top left. Preview shows the selection area.")
        alert.accessoryView = stack
        alert.addButton(withTitle: L.text("套用", "Apply"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        refresh()
    }

    private var steps: [NSStepper] = []
    var region: CGRect? {
        let values = fields.compactMap { Int($0.stringValue) }
        guard values.count == 4, values[0] >= 0, values[1] >= 0, values[2] > 0, values[3] > 0,
              values[2] <= Int(original.width) - values[0],
              values[3] <= Int(original.height) - values[1] else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
    private var mask: MaskColor {
        let value = color.color.usingColorSpace(.sRGB) ?? .black
        return MaskColor(ink: Ink(red: value.redComponent, green: value.greenComponent,
                                  blue: value.blueComponent, width: 1))
    }
    func controlTextDidChange(_ obj: Notification) {
        for i in fields.indices { if let value = Int(fields[i].stringValue) { steps[i].integerValue = value } }
        refresh()
    }
    @objc private func adjust(_ sender: NSStepper) {
        fields[sender.tag].stringValue = String(sender.integerValue)
        refresh()
    }
    @objc private func showDetail() {
        guard let detail else { return }
        let scale = actual.state == .on ? 1 / (alert.window.backingScaleFactor) :
            min(440 / CGFloat(detail.width), 220 / CGFloat(detail.height))
        let size = CGSize(width: CGFloat(detail.width) * scale, height: CGFloat(detail.height) * scale)
        preview.imageScaling = .scaleNone
        preview.image = NSImage(cgImage: detail, size: size)
        preview.setFrameSize(NSSize(width: max(440, size.width), height: max(220, size.height)))
        viewport.contentView.scroll(to: CGPoint(x: (preview.frame.width - 440)/2, y: (preview.frame.height - 220)/2))
        viewport.reflectScrolledClipView(viewport.contentView)
    }

    @objc private func refresh() {
        generation += 1
        let token = generation
        job?.cancel()
        prepared = nil
        detail = nil
        alert.buttons[0].isEnabled = false
        preview.image = nil
        guard let rect = region else {
            dimensions.stringValue = L.text("超出圖片範圍", "Outside image bounds")
            return
        }
        let exceedsBudget = tool != .crop && !document.canRetainPatch(rect, budget: undoBudget)
        alert.buttons[0].title = exceedsBudget
            ? L.text("套用並清除復原紀錄", "Apply and Clear Undo History")
            : L.text("套用", "Apply")
        dimensions.stringValue = L.text("正在產生預覽…", "Rendering preview…")
        let edit = document.snapshot(), selected = tool, ink = mask
        job = ImageJobs.run({
            try selected.apply(to: edit, inside: rect, color: ink)
            let detail = try edit.previewDetail(around: selected == .crop ? nil : rect)
            return (edit, detail)
        }) { [weak self] result in
            guard let self, token == self.generation else { return }
            self.job = nil
            guard case let .success((edit, detail)) = result else {
                self.dimensions.stringValue = L.editError
                return
            }
            self.prepared = edit
            self.detail = detail
            self.showDetail()
            self.dimensions.stringValue = "\(Int(rect.width)) × \(Int(rect.height)) px"
            self.alert.buttons[0].isEnabled = true
        }
    }
    func run() -> (RedactionImage, MaskColor)? {
        defer { generation += 1; job?.cancel(); color.deactivate() }
        guard alert.runModal() == .alertFirstButtonReturn, let prepared else { return nil }
        return (prepared,mask)
    }
}
