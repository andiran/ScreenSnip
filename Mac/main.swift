import AppKit
import Carbon
import UniformTypeIdentifiers

enum CanvasScale {
    case width, fit, manual(CGFloat)

    func layout(image: CGSize, viewport: CGSize) -> (size: CGSize, zoom: CGFloat) {
        let widthScale = viewport.width / image.width
        let fitScale = min(widthScale, viewport.height / image.height)
        let scale: CGFloat
        switch self {
        // Capped at 800% of Fit so a tall, narrow crop doesn't become enormous.
        case .width: scale = min(widthScale, fitScale * 8)
        case .fit: scale = fitScale
        case .manual(let zoom): scale = fitScale * max(0.25, zoom)
        }
        let width = self.isFullWidth && scale == widthScale ? viewport.width : max(1, (image.width * scale).rounded())
        let height = max(1, (image.height * scale).rounded())
        return (CGSize(width: width, height: height), scale / fitScale)
    }

    private var isFullWidth: Bool {
        if case .width = self { return true }
        return false
    }
}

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

    var image: CGImage? {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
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
        if image != nil { addCursorRect(imageRect, cursor: .crosshair) }
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.backdrop.setFill()
        dirtyRect.fill()

        guard let image else {
            let attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.darkGray,
                .font: NSFont.systemFont(ofSize: 15, weight: .medium)
            ]
            let message = NSAttributedString(string: L.empty, attributes: attributes)
            let size = message.size()
            message.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
            return
        }

        NSImage(cgImage: image, size: .zero).draw(
            in: imageRect, from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: nil
        )
        if let selection {
            NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
            NSBezierPath(rect: selection).fill()
            NSColor.white.setStroke()
            let outline = NSBezierPath(rect: selection)
            outline.lineWidth = 1.5
            outline.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard imageRect.contains(point) else { return }
        window?.makeFirstResponder(self)
        anchor = point
    }

    override func mouseDragged(with event: NSEvent) {
        autoscroll(with: event)
        updateSelection(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        updateSelection(at: convert(event.locationInWindow, from: nil))
        defer { clearSelection() }
        guard let selection, selection.width >= 2, selection.height >= 2, let image else { return }
        let frame = imageRect
        let xScale = CGFloat(image.width) / frame.width
        let yScale = CGFloat(image.height) / frame.height
        let x = floor((selection.minX - frame.minX) * xScale)
        let y = floor((selection.minY - frame.minY) * yScale)
        let right = ceil((selection.maxX - frame.minX) * xScale)
        let bottom = ceil((selection.maxY - frame.minY) * yScale)
        let pixels = CGRect(x: x, y: y, width: right - x, height: bottom - y)
        onSelection?(pixels.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height)))
    }

    override func cancelOperation(_ sender: Any?) {
        clearSelection()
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
        anchor = nil
        selection = nil
        needsDisplay = true
    }
}

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered, defer: false
    )
    private let canvas = ImageCanvas()
    private let viewport = NSScrollView()
    private lazy var fullButton = button(L.screen, symbol: "display", action: #selector(captureFullScreen))
    private lazy var smaller = NSButton(title: "−", target: self, action: #selector(zoomOut))
    private lazy var larger = NSButton(title: "＋", target: self, action: #selector(zoomIn))
    private lazy var fit = NSButton(title: L.fit, target: self, action: #selector(fitWindow))
    private lazy var fitWidth = NSButton(title: L.width, target: self, action: #selector(fillWidth))
    private let languagePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let status = NSTextField(labelWithString: L.shortcut)
    private let effectPicker = NSSegmentedControl(labels: [L.mosaic, L.blur, L.solid, L.crop], trackingMode: .selectOne,
                                                  target: nil, action: nil)
    private var screenshot: RedactionImage?
    private var regionCapture: RegionCapture?
    private var capturing: Bool { regionCapture != nil }
    private var prompting = false
    private let clearKey = "clearWhenClosing"
    private var clearOnClose: Bool { UserDefaults.standard.bool(forKey: clearKey) }
    private var statusItem: NSStatusItem?
    private var hotKeys: [UInt32: EventHotKeyRef] = [:]
    private var hotKeyHandler: EventHandlerRef?
    private lazy var captureButton = button(L.area, symbol: "viewfinder", action: #selector(capture))
    private lazy var undoButton = button(L.undo, symbol: "arrow.uturn.backward", action: #selector(undo))
    private lazy var copyButton = button(L.copy, symbol: "doc.on.doc", action: #selector(copyImage))
    private lazy var saveButton = button(L.save, symbol: "square.and.arrow.down", action: #selector(save))

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [clearKey: true])
        registerCaptureHotKeys()
        configureMenus()
        configureWindow()
        status.stringValue = L.hint
        updateControls()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func toggleClear(_ sender: NSMenuItem) {
        UserDefaults.standard.set(!clearOnClose, forKey: clearKey)
        sender.state = clearOnClose ? .on : .off
        if clearOnClose && !window.isVisible && screenshot != nil { showEditor() }
    }

    private func confirmDiscard(_ action: String, clearing: Bool = true) -> Bool {
        guard !prompting, !capturing, window.attachedSheet == nil else { return false }
        guard let screenshot, screenshot.needsConfirmation(clearing: clearing) else { return true }
        prompting = true
        defer { prompting = false }
        showEditor()
        let alert = NSAlert()
        alert.messageText = L.saveQuestion
        alert.informativeText = L.discardWarning
        alert.addButton(withTitle: L.saveAs)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: L.discard + action).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let panel = savePanel()
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            return writePNG(screenshot, to: url)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        confirmDiscard(L.quit) ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !prompting, !capturing, window.attachedSheet == nil else { return false }
        return confirmDiscard(L.close, clearing: clearOnClose)
    }

    func windowWillClose(_ notification: Notification) {
        if clearOnClose { clearDocument() }
    }

    private func clearDocument() {
        screenshot = nil
        effectPicker.selectedSegment = Effect.solid.rawValue
        scaleMode = .width
        updateControls()
        status.stringValue = L.hint
    }

    func applicationWillTerminate(_ notification: Notification) {
        for key in hotKeys.values { UnregisterEventHotKey(key) }
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
    }

    private func registerCaptureHotKeys() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard result == noErr, pressed.signature == 0x53534E50, (pressed.id == 1 || pressed.id == 2) else {
                return OSStatus(eventNotHandledErr)
            }
            let controller = Unmanaged<AppController>.fromOpaque(context).takeUnretainedValue()
            let fullScreen = pressed.id == 2
            DispatchQueue.main.async { controller.requestCapture(fullScreen: fullScreen) }
            return noErr
        }, 1, &eventType, context, &hotKeyHandler)
        guard installed == noErr else { return }
        for (id, code) in [(UInt32(1), kVK_ANSI_2), (UInt32(2), kVK_ANSI_3)] {
            var key: EventHotKeyRef?
            let identifier = EventHotKeyID(signature: 0x53534E50, id: id)
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | shiftKey), identifier,
                                   GetApplicationEventTarget(), 0, &key) == noErr {
                hotKeys[id] = key
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !prompting && !capturing { showEditor() }
        return true
    }

    private func configureWindow() {
        window.delegate = self
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.title = L.title
        window.minSize = CGSize(width: 780, height: 400)
        window.isReleasedWhenClosed = false
        window.center()

        effectPicker.selectedSegment = Effect.solid.rawValue
        effectPicker.setWidth(75, forSegment: 0)
        effectPicker.setWidth(58, forSegment: 1)
        effectPicker.setWidth(90, forSegment: 2)
        effectPicker.setWidth(58, forSegment: 3)
        effectPicker.target = self
        effectPicker.action = #selector(toolChanged)
        effectPicker.setAccessibilityLabel(L.tools)
        saveButton.bezelColor = .controlAccentColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for language in InterfaceLanguage.allCases {
            languagePicker.addItem(withTitle: language.name)
            languagePicker.lastItem?.representedObject = language.rawValue
        }
        languagePicker.selectItem(withTitle: InterfaceLanguage.current().name)
        languagePicker.target = self
        languagePicker.action = #selector(changeEditorLanguage(_:))
        languagePicker.toolTip = "語言 / Language"
        languagePicker.setAccessibilityLabel("語言 / Language")
        let toolbar = NSStackView(views: [captureButton, fullButton, spacer, languagePicker, copyButton, saveButton])
        fitWidth.toolTip = L.widthHint
        smaller.toolTip = L.smaller
        larger.toolTip = L.larger
        zoomLabel.alignment = .center
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        zoomLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let editBar = NSStackView(views: [effectPicker, undoButton, NSView(), smaller, zoomLabel, larger, fitWidth, fit])
        editBar.spacing = 6
        viewport.hasVerticalScroller = true
        viewport.hasHorizontalScroller = true
        viewport.scrollerStyle = .overlay
        viewport.autohidesScrollers = true
        viewport.borderType = .noBorder
        viewport.backgroundColor = ImageCanvas.backdrop
        viewport.documentView = canvas
        viewport.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(viewportResized),
                                               name: NSView.frameDidChangeNotification, object: viewport.contentView)
        toolbar.orientation = .horizontal
        toolbar.spacing = 10

        canvas.setAccessibilityLabel(L.editor)
        canvas.onSelection = { [weak self] area in self?.applyEffect(area) }
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor

        let content = NSView()
        window.contentView = content
        for view in [toolbar, editBar, viewport, status] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            editBar.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
            editBar.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            editBar.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            viewport.topAnchor.constraint(equalTo: editBar.bottomAnchor, constant: 12),
            viewport.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            viewport.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: viewport.bottomAnchor, constant: 11),
            status.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: toolbar.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
    }

    private func languageMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "語言 / Language", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for language in InterfaceLanguage.allCases {
            let option = menuItem(language.name, action: #selector(selectLanguage(_:)))
            option.representedObject = language.rawValue
            option.state = language == InterfaceLanguage.current() ? .on : .off
            menu.addItem(option)
        }
        parent.submenu = menu
        return parent
    }

    @objc private func changeEditorLanguage(_ sender: NSPopUpButton) {
        if let item = sender.selectedItem { selectLanguage(item) }
        sender.selectItem(withTitle: InterfaceLanguage.current().name)
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard !prompting, !capturing, window.attachedSheet == nil,
              let value = sender.representedObject as? String,
              let language = InterfaceLanguage(rawValue: value),
              language != InterfaceLanguage.current() else { return }
        language.save()
        languagePicker.selectItem(withTitle: language.name)
        configureMenus()
        window.title = L.title
        captureButton.title = L.area
        fullButton.title = L.screen
        undoButton.title = L.undo
        copyButton.title = L.copy
        saveButton.title = L.save
        fit.title = L.fit
        fitWidth.title = L.width
        fitWidth.toolTip = L.widthHint
        smaller.toolTip = L.smaller
        larger.toolTip = L.larger
        effectPicker.setAccessibilityLabel(L.tools)
        canvas.setAccessibilityLabel(L.editor)
        for (index, label) in [L.mosaic, L.blur, L.solid, L.crop].enumerated() {
            effectPicker.setLabel(label, forSegment: index)
        }
        if screenshot == nil { status.stringValue = L.hint } else { toolChanged() }
        canvas.needsDisplay = true
    }

    private func configureMenus() {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(languageMenu())
        appMenu.addItem(withTitle: L.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let file = NSMenu(title: L.file)
        file.addItem(menuItem(L.area, action: #selector(capture), key: "n"))
        file.addItem(menuItem(L.screen, action: #selector(captureFullScreen)))
        file.addItem(menuItem(L.save, action: #selector(save), key: "s"))
        file.addItem(withTitle: L.closeWindow, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem()
        fileItem.submenu = file
        main.addItem(fileItem)

        let edit = NSMenu(title: L.edit)
        edit.addItem(menuItem(L.undo, action: #selector(undo), key: "z"))
        edit.addItem(menuItem(L.copyImage, action: #selector(copyImage), key: "c"))
        edit.addItem(.separator())
        // No target: these go to whichever text field has focus.
        edit.addItem(withTitle: L.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        let view = NSMenu(title: L.view)
        view.addItem(menuItem(L.larger, action: #selector(zoomIn), key: "="))
        view.addItem(menuItem(L.smaller, action: #selector(zoomOut), key: "-"))
        view.addItem(menuItem(L.fit, action: #selector(fitWindow), key: "0"))
        let viewItem = NSMenuItem()
        viewItem.submenu = view
        main.addItem(viewItem)
        NSApp.mainMenu = main

        let item = statusItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: L.appName)
        let menu = NSMenu()
        item.button?.toolTip = L.appName
        let regionKey = hotKeys[1] == nil ? L.keyArea : "⌃⇧2"
        let screenKey = hotKeys[2] == nil ? L.keyScreen : "⌃⇧3"
        menu.addItem(menuItem(L.menuArea + regionKey, action: #selector(capture)))
        menu.addItem(menuItem(L.menuScreen + screenKey, action: #selector(captureFullScreen)))
        menu.addItem(menuItem(L.openEditor, action: #selector(openEditor)))
        let privacy = menuItem(L.clear, action: #selector(toggleClear(_:)))
        privacy.state = clearOnClose ? .on : .off
        menu.addItem(languageMenu())
        menu.addItem(privacy)
        menu.addItem(.separator())
        menu.addItem(withTitle: L.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func button(_ title: String, symbol: String, action: Selector) -> NSButton {
        let control = NSButton(title: title,
                               image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage(),
                               target: self, action: action)
        control.bezelStyle = .rounded
        control.imagePosition = .imageLeading
        return control
    }

    private func menuItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func showEditor() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openEditor() {
        if !prompting && !capturing { showEditor() }
    }

    private var scaleMode: CanvasScale = .width

    @objc private func zoomIn() { setScale(.manual(min(8, canvas.zoom * 1.25))) }
    @objc private func zoomOut() { setScale(.manual(canvas.zoom / 1.25)) }
    @objc private func fillWidth() { setScale(.width) }
    @objc private func fitWindow() { setScale(.fit) }
    @objc private func viewportResized() { setScale(scaleMode) }

    private func showNewImage() {
        setScale(.width)
        canvas.scroll(.zero)
    }

    private func setScale(_ mode: CanvasScale) {
        scaleMode = mode
        canvas.resize(to: viewport.contentSize, mode: mode)
        zoomLabel.stringValue = "\(Int((canvas.zoom * 100).rounded()))%"
        smaller.isEnabled = screenshot != nil && canvas.zoom > 0.25
        larger.isEnabled = screenshot != nil && canvas.zoom < 8
        fit.isEnabled = screenshot != nil
        fitWidth.isEnabled = screenshot != nil
    }

    @objc private func toolChanged() {
        status.stringValue = effectPicker.selectedSegment == 3
            ? L.cropHint
            : L.redactHint
    }

    @objc private func capture() { requestCapture(fullScreen: false) }
    @objc private func captureFullScreen() { requestCapture(fullScreen: true) }

    private func requestCapture(fullScreen: Bool) {
        guard confirmDiscard(L.newCapture) else { return }
        startCapture(fullScreen: fullScreen)
    }

    private func startCapture(fullScreen: Bool) {
        guard !capturing else { return }
        let restoreEditor = window.isVisible && !window.isMiniaturized
        let capture = RegionCapture { [weak self] image, message in
            guard let self else { return }
            self.regionCapture = nil
            if let image {
                self.screenshot = RedactionImage(image)
                self.effectPicker.selectedSegment = Effect.solid.rawValue
            }
            self.status.stringValue = message ?? L.cancelled
            self.updateControls()
            // A nil image without an error means the user cancelled selection.
            if image == nil && message == nil && !restoreEditor { return }
            self.showEditor()
            if image != nil { self.showNewImage() }
        }
        regionCapture = capture
        captureButton.isEnabled = false
        window.orderOut(nil)
        capture.begin(fullScreen: fullScreen)
    }

    private func applyEffect(_ area: CGRect) {
        guard let screenshot else { return }
        var edited = false
        defer {
            if edited && !screenshot.canUndo {
                status.stringValue += L.tooLarge
            }
        }
        if effectPicker.selectedSegment == 3 {
            do {
                try screenshot.crop(to: area)
                edited = true
                effectPicker.selectedSegment = Effect.solid.rawValue
                updateControls()
                showNewImage()
                status.stringValue = String(format: L.cropped, screenshot.image.width, screenshot.image.height)
            } catch {
                status.stringValue = L.cropError
            }
            return
        }
        guard let effect = Effect(rawValue: effectPicker.selectedSegment) else { return }
        do {
            try screenshot.apply(effect, inside: area)
            edited = true
            switch effect {
            case .mosaic:
                status.stringValue = L.mosaicDone
            case .blur:
                status.stringValue = L.blurDone
            case .solid:
                status.stringValue = L.solidDone
            }
            updateControls()
        } catch {
            status.stringValue = L.editError
        }
    }

    // While an alert or save panel is up, ⌘Z and ⌘C belong to its text field, never to the image.
    private var panelOpen: Bool { prompting || window.attachedSheet != nil }

    @objc private func undo() {
        if panelOpen {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: self)
            return
        }
        guard !capturing, let screenshot, screenshot.canUndo else { return }
        do {
            let originalSize = CGSize(width: screenshot.image.width, height: screenshot.image.height)
            try screenshot.undo()
            let restoredSize = CGSize(width: screenshot.image.width, height: screenshot.image.height)
            status.stringValue = L.undone
            updateControls()
            if originalSize != restoredSize { showNewImage() }
        } catch {
            status.stringValue = L.undoError
        }
    }

    @objc private func copyImage() {
        if panelOpen {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
            return
        }
        guard !capturing, let screenshot else { return }
        do {
            let data = try screenshot.pngData()
            let item = NSPasteboardItem()
            guard item.setData(data, forType: .png) else { throw ImageError.encoding }
            let pasteboard = NSPasteboard.general
            pasteboard.prepareForNewContents(with: .currentHostOnly)
            guard pasteboard.writeObjects([item]) else { throw ImageError.encoding }
            screenshot.markExported()
            status.stringValue = L.copied
        } catch {
            status.stringValue = L.copyError
        }
    }

    private func savePanel() -> NSSavePanel {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = L.filename
        return panel
    }

    @discardableResult
    private func writePNG(_ document: RedactionImage, to url: URL) -> Bool {
        do {
            try document.pngData().write(to: url, options: .atomic)
            document.markExported()
            status.stringValue = L.saved
            return true
        } catch {
            status.stringValue = L.saveError
            return false
        }
    }

    @objc private func save() {
        guard !prompting, !capturing, let screenshot, window.attachedSheet == nil else { return }
        let panel = savePanel()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            panel.orderOut(nil)
            self.finishSave(screenshot, to: url)
        }
    }

    // A successful save ends the session, whatever the Clear Image on Close setting says.
    // A failed save keeps the editor and image so the user can try again.
    private func finishSave(_ document: RedactionImage, to url: URL) {
        guard writePNG(document, to: url) else { return }
        clearDocument()
        window.close()
    }

    private func updateControls() {
        canvas.image = screenshot?.image
        setScale(scaleMode)
        captureButton.isEnabled = !capturing
        effectPicker.isEnabled = screenshot != nil
        undoButton.isEnabled = screenshot?.canUndo ?? false
        copyButton.isEnabled = screenshot != nil
        saveButton.isEnabled = screenshot != nil
    }
}

extension AppController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard !capturing else { return false }
        // Keep these enabled so their shortcuts still reach the panel's text field.
        if menuItem.action == #selector(undo) || menuItem.action == #selector(copyImage), panelOpen { return true }
        guard !prompting else { return false }
        switch menuItem.action {
        case #selector(zoomIn): return larger.isEnabled
        case #selector(zoomOut): return smaller.isEnabled
        case #selector(fitWindow): return fit.isEnabled
        case #selector(selectLanguage(_:)), #selector(capture), #selector(captureFullScreen), #selector(openEditor): return window.attachedSheet == nil
        case #selector(undo): return screenshot?.canUndo ?? false
        case #selector(save), #selector(copyImage): return screenshot != nil
        default: return true
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let controller = AppController()
    application.delegate = controller
    application.setActivationPolicy(.regular)
    withExtendedLifetime(controller) { application.run() }
}
