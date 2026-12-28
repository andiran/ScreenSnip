import AppKit
import UniformTypeIdentifiers

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = EditorWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered, defer: false
    )
    private let canvas = ImageCanvas()
    private let annotationBar = AnnotationBar()
    private let toolbar = NSStackView()
    private var compactToolbar = false
    private var mask = MaskColor.load()
    private var penInk = Ink.standard
    private var highlightInk = Ink(red: 1, green: 0.85, blue: 0, width: 6)
    private let viewport = NSScrollView()
    private lazy var smaller = NSButton(title: "−", target: self, action: #selector(zoomOut))
    private lazy var larger = NSButton(title: "＋", target: self, action: #selector(zoomIn))
    private lazy var fit = NSButton(title: L.fit, target: self, action: #selector(fitWindow))
    private lazy var fitWidth = NSButton(title: L.width, target: self, action: #selector(fillWidth))
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let status = NSTextField(labelWithString: L.shortcut)
    private let workspace = DocumentWorkspace()
    private var documents: [RedactionImage] { workspace.documents }
    private var active: Int { workspace.active }
    private var viewState: DocumentViewState {
        DocumentViewState(tool: tool, scale: scaleMode, origin: viewport.contentView.bounds.origin,
                          selection: canvas.selectedID)
    }
    private var recording: Recording?
    private var screenshot: RedactionImage? {
        get { workspace.current }
        set {
            if let newValue { workspace.append(newValue, leaving: viewState) }
            else { workspace.clear() }
        }
    }
    private lazy var strip = DocumentStrip(workspace)
    private let sidebar = NSScrollView()
    private var stripWidth: NSLayoutConstraint!
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
    private lazy var sidebarButton = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)!,
                                              target: self, action: #selector(toggleSidebar))

    @objc private func toggleSidebar() {
        UserDefaults.standard.set(stripWidth.constant > 0, forKey: "hideDocumentStrip")
        refreshSidebar()
    }

    private func refreshSidebar() {
        let visible = !documents.isEmpty && !UserDefaults.standard.bool(forKey: "hideDocumentStrip")
        stripWidth.constant = visible ? 144 : 0
        sidebar.isHidden = !visible
        sidebarButton.isEnabled = !documents.isEmpty && !busy
        sidebarButton.toolTip = L.text("顯示或隱藏圖片清單", "Toggle image sidebar")
        sidebarButton.setAccessibilityLabel(sidebarButton.toolTip)
        window.contentView?.layoutSubtreeIfNeeded()
        strip.refresh()
    }

    private var regionCapture: RegionCapture?
    private var importing = false
    private var scanning = false
    private let scanIndicator = NSProgressIndicator()
    private var underMemoryPressure = false
    private let preparation = ScanPreparation()
    private var scanCache: PrivacyScan.Cache?
    private var scanControl: ScanControl?
    private var processing = false
    private var maskingDocument: RedactionImage?
    private var pendingMasks: [(area: CGRect, color: MaskColor)] = []
    private var busy: Bool { processing || regionCapture != nil || recording != nil || importing || scanning }
    private let emptyState = EmptyState()
    private lazy var redoButton = button(L.redo, symbol: "arrow.uturn.forward", action: #selector(redo))
    private var prompting = false
    private var panelOpen: Bool { prompting || window.attachedSheet != nil }
    private let clearKey = "clearWhenClosing"
    private var clearOnClose: Bool { UserDefaults.standard.bool(forKey: clearKey) }
    private var statusItem: NSStatusItem?
    private let hotKeys = CaptureHotKeys()
    private var preferences = EditorPreferences.load()
    private var settings = CaptureSettings.load()
    private var lastArea: CaptureArea?
    private let pins = PinnedImages()
    private let history = CaptureHistory()
    private let captureOptions = NSPopUpButton(frame: .zero, pullsDown: true)
    private let advanced = NSPopUpButton(frame: .zero, pullsDown: true)
    private lazy var captureButton = button(L.area, symbol: "viewfinder", action: #selector(capture))
    private lazy var undoButton = button(L.undo, symbol: "arrow.uturn.backward", action: #selector(undo))
    private lazy var copyButton = button(L.copy, symbol: "doc.on.doc", action: #selector(copyImage))
    private lazy var saveButton = button(L.save, symbol: "square.and.arrow.down", action: #selector(save))

    private var undoBudget = 256 * 1024 * 1024

    private func handlePressure(_ event: DispatchSource.MemoryPressureEvent) {
        let low = !event.intersection([.warning, .critical]).isEmpty
        underMemoryPressure = low
        undoBudget = (low ? 32 : 256) * 1024 * 1024
        guard low else { return }
        preparation.cancel()
        scanCache = nil
        let count = workspace.trimUndo(limit: undoBudget)
        history.clear()
        updateControls()
        if count > 0 { status.stringValue = L.text("記憶體不足，已縮減復原紀錄。", "Low memory. Undo history reduced.") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [clearKey: true])
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            self.handlePressure(self.pressure.data)
        }
        pressure.resume()
        hotKeys.register(settings) { [weak self] mode in self?.requestCapture(mode) }
        configureMenus()
        configureWindow()
        status.stringValue = L.hint
        updateControls()
        if screenshot == nil && !underMemoryPressure { preparation.warmWhenIdle() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func toggleClear(_ sender: NSMenuItem) {
        UserDefaults.standard.set(!clearOnClose, forKey: clearKey)
        sender.state = clearOnClose ? .on : .off
        if clearOnClose && !window.isVisible && screenshot != nil { showEditor() }
    }

    private func confirmDiscard(_ action: String, index: Int? = nil) -> Bool {
        guard !prompting, !busy, window.attachedSheet == nil else { return false }
        guard let screenshot = index.map({ documents[$0] }) ?? screenshot, screenshot.needsConfirmation(clearing: true) else { return true }
        prompting = true
        defer { prompting = false }
        showEditor()
        let alert = NSAlert()
        alert.messageText = (index.map { "#\($0 + 1) · " } ?? "") + L.saveQuestion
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
        confirmAll(L.quit) ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !prompting, !busy, window.attachedSheet == nil else { return false }
        return !clearOnClose || confirmAll(L.close)
    }

    func windowDidBecomeKey(_ notification: Notification) { prepareScan() }
    func windowDidChangeOcclusionState(_ notification: Notification) { prepareScan() }
    func windowDidResignKey(_ notification: Notification) { preparation.cancel() }

    func windowWillClose(_ notification: Notification) {
        preparation.cancel()
        if clearOnClose { clearDocument() }
    }

    private func clearDocument() {
        screenshot = nil
        tool = .solid
        scaleMode = .width
        updateControls()
        status.stringValue = L.hint
    }

    func applicationWillTerminate(_ notification: Notification) {
        preparation.cancel()
        pins.closeAll()
        hotKeys.unregister()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !prompting && !busy { showEditor() }
        return true
    }

    private func configureWindow() {
        window.delegate = self
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.title = L.title
        window.minSize = CGSize(width: 780, height: 460)
        window.isReleasedWhenClosed = false
        window.center()

        tool = .solid
        configureAnnotations()
        saveButton.bezelColor = .controlAccentColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        advanced.bezelStyle = .rounded
        for control in [captureButton, captureOptions, undoButton, redoButton, annotationBar.view,
                        spacer, advanced, copyButton, saveButton] as [NSView] {
            toolbar.addArrangedSubview(control)
        }
        fitWidth.toolTip = L.widthHint
        smaller.toolTip = L.smaller
        larger.toolTip = L.larger
        zoomLabel.alignment = .center
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        zoomLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let zoom = NSStackView(views: [smaller, zoomLabel, larger, fitWidth, fit])
        zoom.spacing = 4
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        toolbar.alignment = .centerY
        refreshToolbarLabels()

        canvas.setAccessibilityLabel(L.editor)
        emptyState.install(on: canvas, target: self, openAction: #selector(openImage), pasteAction: #selector(pasteImage))
        canvas.registerForDraggedTypes(ImageInput.pasteboardTypes)
        canvas.onDrop = { [weak self] board in self?.receive(board) ?? false }
        canvas.magnification = preferences.magnification
        canvas.onSelection = { [weak self] area in self?.applyEffect(area) }
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor

        let content = NSView()
        window.contentView = content
        sidebar.hasVerticalScroller = true
        sidebar.scrollerStyle = .overlay
        sidebar.documentView = strip
        strip.select = { [weak self] index, flags in
            guard let self, !self.busy, !self.panelOpen else { return }
            self.selectDocument(index, modifiers: flags)
        }
        strip.close = { [weak self] index in self?.closeThumbnail(index) }
        strip.context = { [weak self] index in self?.thumbnailMenu(index) }
        stripWidth = sidebar.widthAnchor.constraint(equalToConstant: 0)
        scanIndicator.style = .spinning
        scanIndicator.controlSize = .small
        scanIndicator.isDisplayedWhenStopped = false
        for view in [toolbar, zoom, viewport, status, sidebar, sidebarButton, scanIndicator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            viewport.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
            stripWidth,
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: viewport.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: viewport.bottomAnchor),
            viewport.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            viewport.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: viewport.bottomAnchor, constant: 11),
            sidebarButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            sidebarButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: sidebarButton.trailingAnchor, constant: 10),
            scanIndicator.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            scanIndicator.leadingAnchor.constraint(equalTo: status.trailingAnchor, constant: 6),
            scanIndicator.trailingAnchor.constraint(lessThanOrEqualTo: zoom.leadingAnchor, constant: -8),
            zoom.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            zoom.centerYAnchor.constraint(equalTo: status.centerYAnchor),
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

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard !prompting, !busy, window.attachedSheet == nil,
              let value = sender.representedObject as? String,
              let language = InterfaceLanguage(rawValue: value),
              language != InterfaceLanguage.current() else { return }
        language.save()
        configureMenus()
        window.title = L.title + (documents.isEmpty ? "" : "   ·   " + String(active + 1) + " / " + String(documents.count))
        refreshToolbarLabels()
        emptyState.refresh()
        fit.title = L.fit
        fitWidth.title = L.width
        fitWidth.toolTip = L.widthHint
        smaller.toolTip = L.smaller
        larger.toolTip = L.larger
        canvas.setAccessibilityLabel(L.editor)
        annotationBar.refreshLanguage()
        refreshSidebar()
        status.stringValue = screenshot == nil ? L.hint : tool.hint
        canvas.needsDisplay = true
    }

    // Use the window frame: an oversized stack can stretch the content view beyond it.
    // Leave room for the English tool names, 10-second delay and solid mask controls.
    private var needsCompactToolbar: Bool { window.frame.width < 920 }

    func windowDidResize(_ notification: Notification) {
        if compactToolbar != needsCompactToolbar { refreshToolbarLabels() }
    }

    private func refreshToolbarLabels() {
        compactToolbar = needsCompactToolbar
        toolbar.spacing = compactToolbar ? 3 : 6
        annotationBar.view.spacing = compactToolbar ? 4 : 8
        for control in toolbar.arrangedSubviews.compactMap({ $0 as? NSControl }) {
            control.controlSize = compactToolbar ? .small : .regular
        }
        for (control, label) in [(undoButton, L.undo), (redoButton, L.redo)] {
            control.title = ""
            control.imagePosition = .imageOnly
            control.toolTip = label
            control.setAccessibilityLabel(label)
        }
        for (control, label) in [(captureButton, L.text("截圖", "Capture")), (copyButton, L.copy), (saveButton, L.text("儲存", "Save"))] {
            // Keep a gap even when the localized title starts with a wide glyph.
            control.title = compactToolbar ? label : "\u{2002}" + label
            control.imagePosition = compactToolbar ? .noImage : .imageLeading
            control.imageHugsTitle = true
            control.setAccessibilityLabel(label)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
            control.invalidateIntrinsicContentSize()
        }
    }

    private func configureMenus() {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(menuItem(L.settings + "…", action: #selector(showSettings), key: ","))
        appMenu.addItem(languageMenu())
        appMenu.addItem(menuItem(L.text("查看更新…", "View Updates…"), action: #selector(viewUpdates)))
        appMenu.addItem(withTitle: L.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let file = NSMenu(title: L.file)
        file.addItem(menuItem(L.area, action: #selector(capture), key: "n"))
        file.addItem(menuItem(L.screen, action: #selector(captureFullScreen)))
        file.addItem(menuItem(CaptureMode.window.title, action: #selector(captureWindow)))
        file.addItem(menuItem(CaptureMode.lastArea.title, action: #selector(repeatArea)))
        file.addItem(delayMenu())
        file.addItem(.separator())
        file.addItem(scrollingItem())
        file.addItem(.separator())
        file.addItem(menuItem(L.pin, action: #selector(pinImage), key: "p"))
        file.addItem(.separator())
        file.addItem(menuItem(L.openImage, action: #selector(openImage), key: "o"))
        file.addItem(historyMenu())
        file.addItem(workspaceMenu())
        file.addItem(menuItem(L.decorate, action: #selector(decorate), key: "e"))
        file.addItem(menuItem(L.save, action: #selector(save), key: "s"))
        file.addItem(pageSaveItem())
        file.addItem(menuItem(L.text("關閉目前文件", "Close Current Document"), action: #selector(closeActive), key: "w"))
        let closeWindow = file.addItem(withTitle: L.closeWindow, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        closeWindow.keyEquivalentModifierMask = [.command, .shift]
        let fileItem = NSMenuItem()
        fileItem.submenu = file
        main.addItem(fileItem)

        let edit = NSMenu(title: L.edit)
        edit.addItem(menuItem(L.undo, action: #selector(undo), key: "z"))
        let redoItem = menuItem(L.redo, action: #selector(redo), key: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redoItem)
        edit.addItem(menuItem(L.privacy, action: #selector(scanPrivacy), key: "r"))
        edit.addItem(menuItem(L.ocr, action: #selector(scanText), key: "t"))
        edit.addItem(menuItem(L.copyImage, action: #selector(copyImage), key: "c"))
        edit.addItem(.separator())
        // Cut and Select All are handled directly by the focused text field.
        edit.addItem(withTitle: L.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(menuItem(L.paste, action: #selector(pasteImage), key: "v"))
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
        for (mode, action) in [(CaptureMode.area, #selector(capture)), (.screen, #selector(captureFullScreen)),
                               (.window, #selector(captureWindow)), (.lastArea, #selector(repeatArea))] {
            let shortcut = settings[mode]
            let suffix = shortcut.enabled ? "    " + shortcut.title + (hotKeys.available(mode) ? "" : " · " + L.unavailable) : ""
            menu.addItem(menuItem(mode.title + suffix, action: action))
        }
        menu.addItem(delayMenu())
        menu.addItem(.separator())
        menu.addItem(scrollingItem())
        menu.addItem(menuItem(L.text("結束錄製", "Finish Recording"), action: #selector(stopRecording)))
        menu.addItem(menuItem(L.settings + "…", action: #selector(showSettings)))
        menu.addItem(.separator())
        menu.addItem(menuItem(L.pin, action: #selector(pinImage)))
        menu.addItem(menuItem(L.unlockPins, action: #selector(unlockPins)))
        menu.addItem(menuItem(L.closePins, action: #selector(closePins)))
        menu.addItem(historyMenu())
        menu.addItem(workspaceMenu())
        menu.addItem(.separator())
        menu.addItem(menuItem(L.openImage, action: #selector(openImage)))
        menu.addItem(menuItem(L.openEditor, action: #selector(openEditor)))
        let privacy = menuItem(L.clear, action: #selector(toggleClear(_:)))
        privacy.state = clearOnClose ? .on : .off
        menu.addItem(languageMenu())
        menu.addItem(privacy)
        menu.addItem(.separator())
        menu.addItem(withTitle: L.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        configureToolbarMenus()
    }

    private func configureToolbarMenus() {
        let captures = NSMenu()
        captures.addItem(withTitle: settings.delay == 0 ? "" : "\(settings.delay)s", action: nil, keyEquivalent: "")
        captures.addItem(menuItem(L.screen, action: #selector(captureFullScreen)))
        captures.addItem(menuItem(CaptureMode.window.title, action: #selector(captureWindow)))
        captures.addItem(menuItem(CaptureMode.lastArea.title, action: #selector(repeatArea)))
        captures.addItem(delayMenu())
        captures.addItem(.separator())
        captures.addItem(scrollingItem())
        captureOptions.menu = captures
        captureOptions.toolTip = L.afterCapture + " · " + settings.action.title
        captureOptions.setAccessibilityLabel(L.text("截圖選項", "Capture options"))

        let more = NSMenu()
        more.addItem(withTitle: "⋯", action: nil, keyEquivalent: "")
        more.addItem(menuItem(L.openImage, action: #selector(openImage)))
        more.addItem(menuItem(L.paste, action: #selector(pasteImage)))
        more.addItem(.separator())
        more.addItem(menuItem(L.privacy, action: #selector(scanPrivacy)))
        more.addItem(menuItem(L.ocr, action: #selector(scanText)))
        more.addItem(menuItem(L.pin, action: #selector(pinImage)))
        more.addItem(menuItem(L.decorate, action: #selector(decorate)))
        more.addItem(.separator())
        more.addItem(historyMenu())
        more.addItem(workspaceMenu())
        more.addItem(menuItem(L.settings + "…", action: #selector(showSettings)))
        advanced.menu = more
        advanced.toolTip = L.text("更多", "More")
        advanced.setAccessibilityLabel(advanced.toolTip)
    }

    // Kept apart from the delay submenu because scrolling captures always start without a delay.
    private func scrollingItem() -> NSMenuItem { recordingItem(.scroll) }

    private func recordingItem(_ mode: RecordMode) -> NSMenuItem {
        let item = menuItem(mode.label + "…", action: #selector(startRecording(_:)))
        item.tag = mode.rawValue
        return item
    }

    private func delayMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: L.delay + " · " + L.delayTitle(settings.delay), action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for delay in CaptureSettings.delays {
            let entry = menuItem(L.delayTitle(delay), action: #selector(changeDelay(_:)))
            entry.tag = delay
            entry.state = settings.delay == delay ? .on : .off
            menu.addItem(entry)
        }
        parent.submenu = menu
        return parent
    }

    @objc private func changeDelay(_ sender: NSMenuItem) {
        guard !busy, !panelOpen, CaptureSettings.delays.contains(sender.tag) else { return }
        settings.delay = sender.tag
        settings.save()
        configureMenus()
    }

    @objc private func showSettings() {
        guard !busy, !panelOpen else { return }
        prompting = true
        NSApp.activate(ignoringOtherApps: true)
        CaptureSettingsDialog().run(settings) { next in
            if let failed = self.hotKeys.replace(self.settings, with: next) {
                return next[failed].title + " " + L.text("無法註冊，請更換快捷鍵。", "is unavailable. Choose another shortcut.")
            }
            self.settings = next
            self.settings.save()
            return nil
        }
        preferences = .load()
        canvas.magnification = preferences.magnification
        prompting = false
        configureMenus()
        updateControls()
    }

    @objc private func scanPrivacy() { analyze(detect: true) }
    @objc private func scanText() { analyze(detect: false) }

    private var canPrepareScan: Bool {
        !underMemoryPressure && !busy && !panelOpen && scanCache == nil &&
            window.isKeyWindow && window.occlusionState.contains(.visible) && NSApp.isActive
    }

    private func prepareScan() {
        guard canPrepareScan, let document = screenshot else { preparation.cancel(); return }
        preparation.schedule(document, allowed: { [weak self] in
            self?.canPrepareScan == true && ScanPreparation.powerAllowsWork
        }, completion: { [weak self] cache in
            guard let self, self.canPrepareScan, self.screenshot?.contentID == cache.contentID,
                  ScanPreparation.powerAllowsWork else { return }
            self.scanCache = cache
        })
    }

    private func analyze(detect: Bool) {
        guard !busy, !panelOpen, let document = screenshot else { return }
        let id = document.contentID
        let control = ScanControl { [weak self] region, total in
            // The main queue keeps the reports in order.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.showScanProgress(region, of: total, for: id) } }
        }
        let request = preparation.request
        let pending = preparation.take(id)
        if pending != nil { control.follow(request) }
        let cached = scanCache?.matches(id) == true ? scanCache : nil
        let snapshot = document.snapshot()
        scanning = true
        scanControl = control
        updateActionControls()
        if cached == nil || cached?.result.pendingTiles.isEmpty == false || (detect && cached?.detect == false) {
            status.stringValue = L.scanning
        }
        Task {
            // Avoid flashing a spinner for fast results or leaving it running in a modal loop.
            let indicator = Task {
                try await Task.sleep(nanoseconds: 150_000_000)
                try Task.checkCancellation()
                scanIndicator.startAnimation(nil)
            }
            defer {
                indicator.cancel()
                scanIndicator.stopAnimation(nil)
                scanControl = nil
                scanning = false
                prompting = false
                if screenshot === document && document.contentID == id {
                    updateActionControls()
                } else {
                    updateControls()
                }
            }
            do {
                let (image, result) = try await Task.detached(priority: .userInitiated) {
                    var available = cached
                    if let pending, let result = try? await pending.value {
                        available = PrivacyScan.Cache(contentID: id, detect: false, result: result)
                    }
                    try control.check()
                    return try PrivacyScan.analyze(snapshot, detect: detect, cached: available, control: control)
                }.value
                // Escape may have arrived after the last region finished.
                try control.check()
                scanControl = nil
                indicator.cancel()
                scanIndicator.stopAnimation(nil)
                status.stringValue = tool.hint
                guard screenshot === document, document.contentID == id else { return }
                if !underMemoryPressure && (cached?.detect != true || detect) {
                    scanCache = PrivacyScan.Cache(contentID: id, detect: detect, result: result)
                }
                prompting = true
                if !detect {
                    if result.text.isEmpty {
                        status.stringValue = L.text("未辨識到文字。", "No text recognized.")
                    } else if PrivacyReview.copyText(result.text) { status.stringValue = L.copied }
                    return
                }
                guard !result.findings.isEmpty else {
                    status.stringValue = L.text("未偵測到候選項目，請仍手動檢查。", "No matches found. Check manually before sharing.")
                    return
                }
                let areas = PrivacyReview.show(result, image: image, color: mask)
                guard screenshot === document, document.contentID == id, !areas.isEmpty else { return }
                prompting = false
                status.stringValue = L.text("正在遮蔽…", "Redacting…")
                let color = mask
                let edited = try await Task.detached(priority: .userInitiated) {
                    try snapshot.redact(areas, color: color)
                    return snapshot
                }.value
                guard screenshot === document, document.contentID == id else { return }
                document.acceptEdit(edited)
                tool = .solid
                status.stringValue = L.text("已遮蔽", "Redacted") + " × " + String(areas.count) + (document.canUndo ? "" : L.tooLarge)
            } catch is CancellationError {
                status.stringValue = L.scanCancelled
            } catch {
                status.stringValue = L.text("本機辨識或遮蔽失敗，請手動檢查。", "Local analysis or redaction failed. Review manually.")
            }
        }
    }

    private func showScanProgress(_ region: Int, of total: Int, for id: UUID) {
        guard let scanControl, (try? scanControl.check()) != nil, screenshot?.contentID == id else { return }
        status.stringValue = L.scanning(region, of: total)
    }

    private func cancelScan() {
        guard let scanControl else { return }
        scanControl.cancel()
        status.stringValue = L.cancellingScan
    }

    @objc private func pinImage() {
        guard !busy, !panelOpen, let screenshot else { return }
        do {
            pins.pin(try screenshot.flattened())
            status.stringValue = L.text("已釘選，按右鍵可調整或關閉。", "Pinned. Right-click the image for options or to close.")
        } catch { status.stringValue = L.editError }
    }

    @objc private func unlockPins() { pins.enableInteraction() }
    @objc private func closePins() { pins.closeAll() }


    private func button(_ title: String, symbol: String, action: Selector) -> NSButton {
        let control = NSButton(title: title,
                               image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage(),
                               target: self, action: action)
        control.bezelStyle = .rounded
        control.imagePosition = compactToolbar ? .noImage : .imageLeading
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
        if !prompting && !busy { showEditor() }
    }

    private var scaleMode: CanvasScale = .width

    @objc private func zoomIn() { setScale(.manual(min(8, canvas.zoom * 1.25))) }
    @objc private func zoomOut() { setScale(.manual(canvas.zoom / 1.25)) }
    @objc private func fillWidth() { setScale(.width) }
    @objc private func fitWindow() { setScale(.fit) }
    @objc private func viewportResized() { setScale(scaleMode) }

    private func showNewImage() {
        window.makeFirstResponder(canvas)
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

    private var tool: EditorTool = .solid {
        didSet {
            canvas.sampling = false
            canvas.tool = tool
            syncStyle()
            status.stringValue = tool.hint
        }
    }

    private func configureAnnotations() {
        annotationBar.onTool = { [weak self] value in self?.tool = value }
        annotationBar.onDelete = { [weak self] in self?.deleteSelection() }
        annotationBar.onSample = { [weak self] in
            guard let self, !self.busy, !self.panelOpen else { return }
            self.canvas.sampling.toggle()
            self.status.stringValue = self.canvas.sampling ? L.text("點選圖片取色，按 Esc 取消。", "Click an image pixel. Esc cancels.") : self.tool.hint
        }
        canvas.onSample = { [weak self] point in
            guard let self, !self.busy, let document = self.screenshot else { return }
            do { self.setMask(try MaskColor.sample(document.flattened(), at: point)) }
            catch { self.status.stringValue = L.text("無法取色，請選擇非透明像素。", "Choose a nontransparent pixel.") }
        }
        annotationBar.onStyle = { [weak self] ink in
            guard let self, !self.busy, !self.panelOpen else { return }
            if self.tool == .solid { self.setMask(MaskColor(ink: ink)); return }
            if var selected = self.canvas.selected {
                selected.ink = ink
                self.commit(selected)
            } else {
                if self.tool == .mark(.highlighter) { self.highlightInk = ink } else { self.penInk = ink }
                self.canvas.ink = ink
            }
        }
        canvas.onSelect = { [weak self] _ in self?.syncStyle() }
        canvas.onCommit = { [weak self] mark in self?.commit(mark) }
        canvas.onText = { [weak self] mark in self?.editText(mark) }
        window.onShortcut = { [weak self] key in
            guard let self, !self.panelOpen, self.screenshot != nil else { return false }
            if self.busy {
                if self.scanControl != nil, key == "\u{1b}" { self.cancelScan(); return true }
                guard self.maskingDocument != nil, key == "\u{1b}" else { return false }
                self.canvas.cancelOperation(nil)
                return true
            }
            switch key {
            case "\u{7f}", "\u{f728}", "\u{8}": self.deleteSelection()
            case "\u{1b}": self.canvas.sampling = false; self.canvas.cancelOperation(nil); self.status.stringValue = self.tool.hint
            default:
                guard let value = EditorTool.allCases.first(where: { $0.key == key }) else { return false }
                self.tool = value
            }
            return true
        }
    }

    private func setMask(_ value: MaskColor) {
        canvas.sampling = false
        mask = value
        mask.save()
        syncStyle()
        status.stringValue = L.solid + "  " + mask.hex + "  ·  100%"
    }

    private func syncStyle() {
        let current = canvas.selected
        canvas.ink = current?.ink ?? (tool == .mark(.highlighter) ? highlightInk : penInk)
        annotationBar.setInk(tool == .solid ? mask.ink : canvas.ink)
        annotationBar.update(tool: tool, editable: screenshot != nil && !busy, selected: current != nil)
    }

    private func commit(_ mark: Annotation) {
        guard !busy, !panelOpen, let screenshot else { return }
        screenshot.put(mark)
        updateControls()
        status.stringValue = tool.hint
    }

    private func deleteSelection() {
        guard !busy, !panelOpen, let id = canvas.selectedID, let screenshot else { return }
        screenshot.remove(id)
        updateControls()
        status.stringValue = tool.hint
    }

    private func editText(_ mark: Annotation) {
        guard !busy, !panelOpen else { return }
        prompting = true
        let alert = NSAlert()
        alert.messageText = L.text("文字標註", "Text annotation")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        input.stringValue = mark.text
        input.placeholderString = L.text("輸入文字", "Enter text")
        alert.accessoryView = input
        alert.addButton(withTitle: L.text("確定", "OK"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = input
        let response = alert.runModal()
        prompting = false
        let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard response == .alertFirstButtonReturn, !value.isEmpty else { return }
        var updated = mark
        updated.text = value
        commit(updated)
    }

    @objc private func openImage() {
        guard !busy, !panelOpen else { return }
        showEditor()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ImageInput.types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            panel.orderOut(nil)
            // Wait until AppKit has detached the sheet before checking panelOpen.
            DispatchQueue.main.async { [weak self] in self?.load(.file(url)) }
        }
    }

    @objc private func pasteImage() {
        if panelOpen {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
            return
        }
        _ = receive(.general)
    }

    private func receive(_ board: NSPasteboard) -> Bool {
        guard !busy, !panelOpen else { return false }
        guard let input = ImageInput(from: board) else {
            showEditor()
            status.stringValue = L.invalidImage
            return false
        }
        load(input)
        return true
    }

    private func load(_ input: ImageInput) {
        guard !busy, !panelOpen else { return }
        showEditor()
        importing = true
        updateControls()
        status.stringValue = L.loading
        // Decode first so an invalid file never discards the current session.
        Task {
            let result = await Task.detached(priority: .userInitiated) { try input.decode() }.result
            importing = false
            updateControls()
            switch result {
            case .success(let image):
                status.stringValue = screenshot == nil ? L.hint : tool.hint

                screenshot = RedactionImage(image)
                tool = .solid
                updateControls()
                showNewImage()
                status.stringValue = tool.hint
            case .failure(let error):
                status.stringValue = (error as? ImageInput.Failure) == .tooLarge ? L.imageLimit : L.invalidImage
            }
        }
    }

    @objc private func capture() { requestCapture(.area) }
    @objc private func captureFullScreen() { requestCapture(.screen) }
    @objc private func captureWindow() { requestCapture(.window) }
    @objc private func repeatArea() { requestCapture(.lastArea) }

    private func requestCapture(_ mode: CaptureMode) {
        guard !busy, !panelOpen else { return }
        if mode == .lastArea && lastArea == nil {
            showEditor()
            status.stringValue = L.text("請先成功擷取一次區域。", "Capture an area first.")
            return
        }
        let action = settings.action

        let restoreEditor = window.isVisible && !window.isMiniaturized
        let capture = RegionCapture(delay: settings.delay) { [weak self] image, message, area in
            guard let self else { return }
            self.regionCapture = nil
            if let area { self.lastArea = area }
            guard let image else {
                self.status.stringValue = message ?? L.cancelled
                if restoreEditor || message != nil { self.showEditor() }
                return
            }
            self.finishCapture(image, action: action, restoreEditor: restoreEditor)
        }
        regionCapture = capture
        window.orderOut(nil)
        capture.begin(mode, lastArea: lastArea)
    }

    private func finishCapture(_ image: CGImage, action: CaptureAction, restoreEditor: Bool) {
        history.record(image)
        let document = RedactionImage(image, isCapture: true)
        // Quick actions leave any existing document, annotations and undo stack intact.
        switch action {
        case .edit:
            screenshot = document
            tool = .solid
            updateControls()
            showEditor()
            showNewImage()
            return
        case .copy:
            if image.width * image.height >= 2_000_000 {
                processCapture(document, destination: nil, restoreEditor: restoreEditor)
                return
            }
            do {
                try PNGClipboard.write(document.pngData())
                status.stringValue = L.copied
            } catch {
                recoverCapture(document, message: L.copyError)
                return
            }
        case .pin:
            pins.pin(image)
        case .save:
            prompting = true
            NSApp.activate(ignoringOtherApps: true)
            let panel = savePanel()
            let accepted = panel.runModal() == .OK
            prompting = false
            if accepted, let url = panel.url {
                if image.width * image.height >= 2_000_000 {
                    processCapture(document, destination: url, restoreEditor: restoreEditor)
                    return
                }
                if !saveCapture(document, to: url) { return }
            }
        }
        if restoreEditor { showEditor() }
    }

    private func processCapture(_ document: RedactionImage, destination: URL?, restoreEditor: Bool) {
        processing = true
        updateControls()
        status.stringValue = L.text("處理中…", "Processing…")
        let copy = document.snapshot()
        ImageJobs.run({ () throws -> Data? in
            let data = try copy.pngData()
            guard let destination else { return data }
            try data.write(to: destination, options: .atomic)
            return nil
        }) { [weak self] result in
            guard let self else { return }
            self.processing = false
            self.updateControls()
            do {
                if let data = try result.get() { try PNGClipboard.write(data) }
                self.status.stringValue = destination == nil ? L.copied : L.saved
                if restoreEditor { self.showEditor() }
            } catch {
                self.recoverCapture(document, message: destination == nil ? L.copyError : L.saveError)
            }
        }
    }

    private func saveCapture(_ document: RedactionImage, to url: URL) -> Bool {
        if writePNG(document, to: url) { return true }
        recoverCapture(document, message: L.saveError)
        return false
    }

    private func recoverCapture(_ document: RedactionImage, message: String) {
        screenshot = document
        restoreView(DocumentViewState(), reveal: true)
        status.stringValue = message + L.text(" 已保留新截圖。", " New capture kept open.")
    }

    private func performJob<T>(for document: RedactionImage, failure: String,
                               work: @escaping () throws -> T, finish: @escaping (T) -> Void) {
        guard !busy, screenshot === document else { return }
        processing = true
        updateControls()
        status.stringValue = L.text("處理中…", "Processing…")
        ImageJobs.run(work) { [weak self] result in
            guard let self else { return }
            self.processing = false
            self.updateControls()
            guard self.screenshot === document else { return }
            switch result {
            case let .success(value): finish(value)
            case .failure: self.status.stringValue = failure
            }
        }
    }

    private func applyEffect(_ area: CGRect) {
        guard !panelOpen, let screenshot else { return }
        let selected = tool, ink = mask
        if selected == .solid, maskingDocument === screenshot {
            pendingMasks.append((area, ink))
            return
        }
        guard !busy else { return }
        let preview = preferences.preview == .all || (selected == .crop && preferences.preview == .cropOnly)
        if preview || (selected != .crop && !screenshot.canRetainPatch(area, budget: undoBudget)) {
            previewEdit(screenshot, area, selected, ink)
        } else if selected == .solid {
            maskingDocument = screenshot
            processing = true
            updateControls()
            renderMask(screenshot, area, ink)
        } else {
            let result = screenshot.snapshot()
            performJob(for: screenshot, failure: selected == .crop ? L.cropError : L.editError, work: {
                try selected.apply(to: result, inside: area, color: ink)
                return result
            }) { self.finishEdit(screenshot, $0, selected) }
        }
    }

    private func previewEdit(_ document: RedactionImage, _ area: CGRect, _ selected: EditorTool, _ ink: MaskColor) {
        prompting = true
        defer { prompting = false }
        do {
            let dialog = try EditPreview(document, area: area, tool: selected, mask: ink, undoBudget: undoBudget)
            guard let (result, color) = dialog.run(), screenshot === document else { return }
            if selected == .solid && color != ink { setMask(color) }
            finishEdit(document, result, selected)
        } catch { status.stringValue = selected == .crop ? L.cropError : L.editError }
    }

    // Keep only geometry and color in the queue. Snapshot after the preceding edit
    // has been accepted so overlapping masks and their undo patches stay ordered.
    private func renderMask(_ document: RedactionImage, _ area: CGRect, _ ink: MaskColor) {
        let edit = document.snapshot()
        status.stringValue = L.text("處理中…", "Processing…")
        ImageJobs.run({
            try edit.apply(.solid, inside: area, color: ink)
        }) { [weak self] result in
            guard let self else { return }
            guard self.screenshot === document else { self.endMasking(); return }
            guard case .success = result else {
                self.endMasking()
                self.status.stringValue = L.maskInterrupted
                return
            }
            document.acceptEdit(edit)
            self.status.stringValue = L.solidDone
            while !self.pendingMasks.isEmpty {
                let next = self.pendingMasks.removeFirst()
                if document.canRetainPatch(next.area, budget: self.undoBudget) {
                    self.updateControls()
                    self.renderMask(document, next.area, next.color)
                    return
                }
                // Memory pressure can change the undo budget while a mask waits.
                self.previewEdit(document, next.area, .solid, next.color)
                guard self.screenshot === document else { break }
            }
            self.endMasking()
        }
    }

    private func endMasking() {
        pendingMasks.removeAll()
        maskingDocument = nil
        processing = false
        updateControls()
    }

    private func finishEdit(_ document: RedactionImage, _ result: RedactionImage, _ selected: EditorTool) {
        document.acceptEdit(result)
        updateControls()
        switch selected {
        case .crop:
            tool = .solid
            showNewImage()
            status.stringValue = String(format: L.cropped, document.image.width, document.image.height)
        case .solid: status.stringValue = L.solidDone
        case .mosaic: status.stringValue = L.mosaicDone
        case .blur: status.stringValue = L.blurDone
        case .select, .mark: return
        }
        if !document.canUndo { status.stringValue += L.tooLarge }
    }

    // While a panel is up, editing shortcuts belong to its text field.
    @objc private func undo() { changeHistory(redoing: false) }
    @objc private func redo() { changeHistory(redoing: true) }

    private func changeHistory(redoing: Bool) {
        if panelOpen {
            NSApp.sendAction(Selector(redoing ? "redo:" : "undo:"), to: nil, from: self)
            return
        }
        guard !busy, let screenshot, redoing ? screenshot.canRedo : screenshot.canUndo else { return }
        do {
            let oldSize = CGSize(width: screenshot.image.width, height: screenshot.image.height)
            if redoing { try screenshot.redo() } else { try screenshot.undo() }
            status.stringValue = redoing ? L.redone : L.undone
            updateControls()
            if oldSize != CGSize(width: screenshot.image.width, height: screenshot.image.height) { showNewImage() }
        } catch {
            status.stringValue = redoing ? L.redoError : L.undoError
        }
    }

    @objc private func copyImage() {
        if panelOpen {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
            return
        }
        guard !busy, let screenshot else { return }
        do {
            try confirmAndCopy(screenshot)
        } catch {
            status.stringValue = L.copyError
        }
    }

    private func confirmAndCopy(_ document: RedactionImage, rendered: CGImage? = nil,
                                to board: NSPasteboard = .general) throws {
        guard !busy else { return }
        let wasPrompting = prompting
        prompting = true
        defer { prompting = wasPrompting }

        let choice = CopyPrompt.choose(preferences.copy)
        guard choice == .alertFirstButtonReturn || choice == .alertThirdButtonReturn,
              screenshot === document else { return }

        let output = rendered.map { RedactionImage($0) } ?? document
        if output.image.width * output.image.height >= 2_000_000 {
            let copy = output.snapshot()
            performJob(for: document, failure: L.copyError, work: { try copy.pngData() }) { data in
                do { try self.completeCopy(data, document, choice, board) }
                catch { self.status.stringValue = L.copyError }
            }
            return
        }
        try completeCopy(output.pngData(), document, choice, board)
    }

    private func completeCopy(_ data: Data, _ document: RedactionImage,
                              _ choice: NSApplication.ModalResponse, _ board: NSPasteboard) throws {
        try PNGClipboard.write(data, to: board)
        if choice == .alertFirstButtonReturn {
            status.stringValue = L.copied
            return
        }
        document.markExported()
        history.forget(document)
        // Closing the window can clear every document via windowWillClose.
        window.orderOut(nil)
        removeActive(reveal: false)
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
        guard !prompting, !busy, let screenshot, window.attachedSheet == nil else { return }
        let panel = savePanel()
        if let page = screenshot.page { panel.nameFieldStringValue = PageExport.name(page) }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            panel.orderOut(nil)
            self.finishSave(screenshot, to: url)
        }
    }

    // Apply the selected behavior only after a successful write.
    // A failed save keeps the editor and image so the user can try again.
    private func finishSave(_ document: RedactionImage, to url: URL) {
        guard !busy, screenshot === document else { return }
        if document.image.width * document.image.height >= 2_000_000 {
            let copy = document.snapshot()
            performJob(for: document, failure: L.saveError, work: {
                try copy.pngData().write(to: url, options: .atomic)
            }) { _ in
                document.markExported()
                self.status.stringValue = L.saved
                self.afterSave()
            }
        } else if writePNG(document, to: url) { afterSave() }
    }

    private func afterSave() {
        switch preferences.save {
        case .close: removeActive()
        case .keep: updateControls()
        case .hide:
            window.orderOut(nil)
            removeActive(reveal: false)
        }
    }

    private func updateControls() {
        if scanCache?.contentID != screenshot?.contentID { scanCache = nil }
        let trimmed = workspace.trimUndo(limit: undoBudget)
        refreshSidebar()
        if trimmed > 0 { status.stringValue = L.text("已縮減舊復原紀錄。", "Older undo history reduced.") }
        window.title = L.title + (documents.isEmpty ? "" : "   ·   " + String(active + 1) + " / " + String(documents.count))
        canvas.image = screenshot?.image
        canvas.annotations = screenshot?.annotations ?? []
        canvas.nextNumber = screenshot?.nextNumber ?? 1
        setScale(scaleMode)
        emptyState.view.isHidden = screenshot != nil
        emptyState.refresh(loading: importing)
        updateActionControls()
        prepareScan()
    }

    // A read-only scan changes availability, not the canvas, zoom or thumbnails.
    private func updateActionControls() {
        syncStyle()
        sidebarButton.isEnabled = !documents.isEmpty && !busy
        for button in [captureButton, captureOptions, advanced] { button.isEnabled = !busy }
        let editable = !busy && screenshot != nil
        undoButton.isEnabled = !busy && screenshot?.canUndo == true
        redoButton.isEnabled = !busy && screenshot?.canRedo == true
        switch preferences.copy {
        case .ask: copyButton.toolTip = L.text("複製圖片並選擇是否保留", "Copy and choose whether to keep this image")
        case .keep: copyButton.toolTip = L.text("只複製", "Copy Only")
        case .discard: copyButton.toolTip = L.text("複製並刪除目前文件", "Copy and delete current document")
        }
        copyButton.isEnabled = editable
        saveButton.isEnabled = editable
    }
}

extension AppController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(stopRecording) { return recording != nil }
        guard !busy else { return false }
        // Keep these enabled so their shortcuts still reach the panel's text field.
        if panelOpen {
            switch menuItem.action {
            case #selector(undo), #selector(redo), #selector(copyImage), #selector(pasteImage): return true
            default: return false
            }
        }
        switch menuItem.action {
        case #selector(joinDocuments(_:)): return documents.count > 1
        case #selector(savePages): return screenshot?.page != nil
        case #selector(closeActive): return screenshot != nil
        case #selector(zoomIn): return larger.isEnabled
        case #selector(zoomOut): return smaller.isEnabled
        case #selector(fitWindow): return fit.isEnabled
        case #selector(redo): return screenshot?.canRedo ?? false
        case #selector(undo): return screenshot?.canUndo ?? false
        case #selector(decorate), #selector(scanPrivacy), #selector(scanText), #selector(save), #selector(copyImage), #selector(pinImage): return screenshot != nil
        case #selector(repeatArea): return lastArea != nil
        case #selector(unlockPins): return pins.panels.contains { $0.ignoresMouseEvents }
        case #selector(closePins): return !pins.panels.isEmpty
        default: return true
        }
    }
}

extension AppController: NSMenuDelegate {
    private func historyMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: L.history, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.delegate = self
        parent.submenu = submenu
        return parent
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu.identifier?.rawValue == "workspace" {
            populateWorkspace(menu)
            return
        }
        let toggle = menuItem(L.text("本次執行保留原始截圖", "Keep originals this session"), action: #selector(toggleHistory))
        toggle.state = history.enabled ? .on : .off
        menu.addItem(toggle)
        guard history.enabled else { return }
        menu.addItem(.separator())
        for (index, image) in history.images.enumerated() {
            let title = "#\(index + 1)   \(image.width) × \(image.height) px"
            let item = menuItem(title, action: #selector(restoreHistory(_:)))
            item.tag = index
            menu.addItem(item)
        }
        if history.images.isEmpty {
            menu.addItem(withTitle: L.text("尚無截圖", "No captures yet"), action: nil, keyEquivalent: "")
        } else {
            menu.addItem(.separator())
            menu.addItem(menuItem(L.text("清空歷史", "Clear History"), action: #selector(clearHistory)))
        }
    }

    @objc private func toggleHistory() {
        guard !panelOpen, !busy else { return }
        if history.enabled { history.enable(false); return }
        prompting = true
        defer { prompting = false }
        let alert = NSAlert()
        alert.messageText = L.history
        alert.informativeText = L.text("開啟後，即使關閉編輯器，也會在記憶體保留最多 10 張未遮蔽的原始截圖（上限 128 MiB）。關閉功能或結束程式會清空。",
                                      "Keep up to 10 unredacted captures (128 MiB) in memory even after closing the editor. Disable or quit to clear them.")
        alert.addButton(withTitle: L.text("開啟", "Enable"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { history.enable(true) }
    }

    @objc private func clearHistory() { history.clear() }

    @objc private func restoreHistory(_ sender: NSMenuItem) {
        guard !busy, !panelOpen, history.images.indices.contains(sender.tag) else { return }
        screenshot = RedactionImage(history.images[sender.tag], isCapture: true)
        tool = .solid
        updateControls()
        showEditor()
        showNewImage()
        status.stringValue = L.text("已開啟未遮蔽的原始截圖。", "Opened an unredacted original.")
    }

    @objc private func decorate() {
        guard !panelOpen, !busy, let screenshot else { return }
        showEditor()
        prompting = true
        defer { prompting = false }
        do {
            let source = try screenshot.flattened()
            let dialog = ExportDialog(source)
            guard let output = dialog.run() else { return }
            let style = dialog.style
            let rendered = try style.render(source)
            switch output {
            case .save:
                let panel = NSSavePanel()
                panel.allowedContentTypes = [style.format.type]
                panel.nameFieldStringValue = L.text("截圖", "Screenshot") + "." + (style.format.type.preferredFilenameExtension ?? "png")
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try style.encode(rendered).write(to: url, options: .atomic)
                screenshot.markExported()
                refreshSidebar()
                status.stringValue = L.text("已另存圖片。", "Image exported.")
            case .copy:
                try confirmAndCopy(screenshot, rendered: rendered)
            case .share:
                let image = NSImage(cgImage: rendered, size: .zero)
                NSSharingServicePicker(items: [image]).show(relativeTo: advanced.bounds, of: advanced, preferredEdge: .minY)
            }
        } catch { status.stringValue = L.text("無法匯出圖片，請檢查尺寸和儲存位置。", "Export failed. Check image size and destination.") }
    }
}

extension AppController {
    @objc private func viewUpdates() {
        NSWorkspace.shared.open(URL(string: "https://github.com/andiran/ScreenSnip/releases/latest")!)
    }

    private func workspaceMenu() -> NSMenuItem {
        let item = NSMenuItem(title: L.text("錄製與文件", "Recording & Documents"), action: nil, keyEquivalent: "")
        let menu = NSMenu()
        menu.identifier = .init("workspace")
        menu.delegate = self
        item.submenu = menu
        return item
    }

    private func populateWorkspace(_ menu: NSMenu) {
        for mode in RecordMode.allCases where mode != .scroll { menu.addItem(recordingItem(mode)) }
        menu.addItem(.separator())
        for (i, title) in [L.text("垂直拼接全部", "Stack All Vertically"), L.text("水平拼接全部", "Join All Horizontally")].enumerated() {
            let item = menuItem(title, action: #selector(joinDocuments(_:)))
            item.tag = i
            menu.addItem(item)
        }
        if screenshot?.page != nil { menu.addItem(pageSaveItem()) }
        menu.addItem(menuItem(L.text("關閉目前文件", "Close Current Document"), action: #selector(closeActive)))
        menu.addItem(.separator())
        for (i, doc) in documents.enumerated() {
            let item = menuItem("#\(i+1)   \(doc.image.width) × \(doc.image.height) px" + (doc.isExported ? "" : " •"),
                                action: #selector(switchDocument(_:)))
            item.state = active == i ? .on : .off
            item.tag = i
            menu.addItem(item)
        }
    }

    private func restoreView(_ state: DocumentViewState, reveal: Bool) {
        scaleMode = state.scale
        tool = state.tool
        updateControls()
        if let id = state.selection, canvas.annotations.contains(where: { $0.id == id }) {
            canvas.selectedID = id
        }
        canvas.scroll(state.origin)
        window.makeFirstResponder(canvas)
        if reveal { showEditor() }
    }

    private func selectDocument(_ index: Int, modifiers: NSEvent.ModifierFlags = [], preserveGroup: Bool = false) {
        guard !busy, documents.indices.contains(index) else { return }
        let state = workspace.select(index, leaving: viewState, modifiers: modifiers, preserveGroup: preserveGroup)
        restoreView(state, reveal: true)
    }

    @objc private func switchDocument(_ item: NSMenuItem) { selectDocument(item.tag) }

    private func confirmAll(_ action: String) -> Bool {
        guard !busy, !panelOpen else { return false }
        let original = active
        for i in documents.indices where !documents[i].isExported {
            if active != i { selectDocument(i) }
            guard confirmDiscard(action) else { return false }
        }
        if active != original { selectDocument(original) }
        return true
    }

    private func thumbnailMenu(_ index: Int) -> NSMenu? {
        guard !busy, !panelOpen, documents.indices.contains(index) else { return nil }
        selectDocument(index, preserveGroup: true)
        let menu = NSMenu()
        let count = workspace.selected.count
        menu.addItem(menuItem(L.copyImage + " #\(index+1)", action: #selector(copyImage)))
        menu.addItem(menuItem(L.save + " #\(index+1)…", action: #selector(save)))
        menu.addItem(.separator())
        if screenshot?.page != nil { menu.addItem(pageSaveItem()) }
        let label = count > 1 ? L.text("刪除所選的 \(count) 張圖片", "Delete \(count) Selected Images")
                              : L.text("刪除圖片", "Delete Image")
        menu.addItem(menuItem(label, action: #selector(deleteSelected)))
        return menu
    }

    @objc private func deleteSelected() {
        guard !busy, !panelOpen, screenshot != nil else { return }
        let group = workspace.selected
        guard !group.isEmpty else { return }
        let unsaved = group.filter { !documents[$0].isExported }.count
        prompting = true
        defer { prompting = false }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.text("刪除所選的 \(group.count) 張圖片？", "Delete \(group.count) selected images?")
        alert.informativeText = L.text("其中 \(unsaved) 張尚未儲存。將移除所選文件、復原紀錄和對應的截圖歷史。其他文件和磁碟上的原始檔會保留。",
            "\(unsaved) unsaved. Selected documents, undo history and matching capture history will be removed. Other documents and files on disk stay intact.")
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\r"
        alert.addButton(withTitle: L.text("刪除所選圖片", "Delete Selected Images")).hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        for index in group { history.forget(documents[index]) }
        if let state = workspace.remove(group) { restoreView(state, reveal: true) }
        else { clearDocument(); window.close() }
    }

    private func closeThumbnail(_ index: Int) {
        guard documents.indices.contains(index), confirmDiscard(L.close, index: index) else { return }
        if index == active { removeActive() }
        else {
            _ = workspace.remove(IndexSet(integer: index))
            updateControls()
        }
    }

    @objc private func closeActive() { closeThumbnail(active) }

    private func removeActive(reveal: Bool = true) {
        if let state = workspace.removeCurrent() {
            restoreView(state, reveal: reveal)
        } else {
            clearDocument()
            if reveal { window.close() }
        }
    }

    private func openPages(_ pages: [CGImage], capture: Bool, message: String? = nil) {
        guard !pages.isEmpty else { return }
        let first = documents.count
        let group = UUID(), prefix = PageExport.prefix()
        for (index, image) in pages.enumerated() {
            let info = pages.count > 1 ? RedactionImage.Page(group: group, number: index + 1,
                                                             count: pages.count, prefix: prefix) : nil
            workspace.append(RedactionImage(image, isCapture: capture, page: info),
                             leaving: index == 0 ? viewState : DocumentViewState())
        }
        restoreView(workspace.select(first, leaving: DocumentViewState()), reveal: true)
        if pages.count > 1 {
            status.stringValue = L.text("已分成 \(pages.count) 頁，可右鍵儲存整組。", "Split into \(pages.count) pages. Right-click to save the group.")
        } else if capture {
            status.stringValue = L.text("請檢查接縫和遺漏內容。", "Check seams and missing content.")
        }
        if let message { status.stringValue = message + " " + status.stringValue }
    }

    private func pageSaveItem() -> NSMenuItem {
        menuItem(L.text("儲存這組所有開啟的分頁…", "Save All Open Pages in Group…"), action: #selector(savePages))
    }

    @objc private func savePages() {
        guard !busy, !panelOpen, let document = screenshot, document.page != nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L.text("儲存分頁", "Save Pages")
        panel.message = L.text("同名檔案會自動編號。完成後保留所有分頁。", "Existing names get a suffix. All pages stay open.")
        prompting = true
        let accepted = panel.runModal() == .OK
        prompting = false
        if accepted, let folder = panel.url { saveGroup(document, to: folder) }
    }

    private func saveGroup(_ document: RedactionImage, to folder: URL) {
        guard !busy, let group = document.page?.group else { return }
        let pages = documents.filter { $0.page?.group == group }
        let copies = pages.map { $0.snapshot() }
        performJob(for: document, failure: L.saveError, work: { PageExport.batch(copies, in: folder) }) { results in
            var failed: [String] = []
            for (page, result) in zip(pages, results) {
                if case .success = result { page.markExported() }
                else if let info = page.page { failed.append(String(info.number)) }
            }
            self.refreshSidebar()
            let saved = pages.count - failed.count
            self.status.stringValue = L.text("已儲存 \(saved)/\(pages.count) 頁。", "Saved \(saved)/\(pages.count) pages.")
            if !failed.isEmpty {
                let alert = NSAlert()
                alert.messageText = self.status.stringValue
                alert.informativeText = L.text("儲存失敗的分頁仍保留在編輯器中。頁碼 ", "Failed pages remain open. Page numbers ") + failed.joined(separator: ", ")
                alert.beginSheetModal(for: self.window)
            }
        }
    }

    @objc private func joinDocuments(_ sender: NSMenuItem) {
        guard !busy, !panelOpen, documents.count >= 2 else { return }
        do {
            let horizontal = sender.tag == 1
            let widths = documents.map { $0.image.width }
            let heights = documents.map { $0.image.height }
            if horizontal {
                try ImageInput.checkSize(width: widths.reduce(0,+), height: heights.max()!)
            } else if heights.reduce(0,+) > Stitch.capturePixels / widths.max()! {
                status.stringValue = L.text("垂直拼接超過 9,600 萬像素，請減少圖片數量。", "Vertical join exceeds 96 MP. Use fewer images.")
                return
            }
            guard let document = screenshot else { return }
            let copies = documents.map { $0.snapshot() }
            performJob(for: document, failure: L.editError, work: {
                var inputs = try copies.map { try $0.flattened() }
                return horizontal ? [try Stitch.combine(inputs, horizontal: true)] : try Stitch.verticalPages(&inputs)
            }) { self.openPages($0, capture: false) }
        } catch ImageInput.Failure.tooLarge { status.stringValue = L.imageLimit }
        catch { status.stringValue = L.editError }
    }

    @objc private func stopRecording() { recording?.finish() }

    @objc private func startRecording(_ sender: NSMenuItem) {
        guard !busy, !panelOpen, let mode = RecordMode(rawValue: sender.tag) else { return }
        prompting = true
        let alert = NSAlert()
        alert.messageText = mode.label
        alert.informativeText = mode == .scroll
            ? L.text("框選內容，避開固定標頭。慢慢往下捲動，每次保留至少一半重疊，完成後檢查接縫。", "Select content without fixed headers. Scroll down slowly with at least half overlap. Check seams when finished.")
            : L.text("框選後立即錄製，不含音訊或自動遮蔽。GIF 最長 15 秒，MP4 最長 10 分鐘。", "Recording begins after selection, without audio or redaction. GIF: 15 seconds. MP4: 10 minutes.")
        alert.addButton(withTitle: L.area)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        let accepted = alert.runModal() == .alertFirstButtonReturn
        prompting = false
        guard accepted else { return }
        let picker = RegionCapture(delay: 0) { [weak self] _, message, _ in
            self?.regionCapture = nil
            self?.showEditor()
            self?.status.stringValue = message ?? L.cancelled
        }
        picker.onArea = { [weak self] area in
            guard let self else { return }
            self.regionCapture = nil
            let session = Recording(mode: mode) { [weak self] image, url, error in
                guard let self else { return }
                self.recording = nil
                self.showEditor()
                if let pages = image {
                    self.openPages(pages, capture: true, message: error)
                } else if let url {
                    self.prompting = true
                    defer { self.prompting = false }
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [mode == .gif ? .gif : .mpeg4Movie]
                    panel.nameFieldStringValue = "ScreenSnip." + url.pathExtension
                    while panel.runModal() == .OK, let destination = panel.url {
                        do {
                            try Data(contentsOf: url, options: .mappedIfSafe).write(to: destination, options: .atomic)
                            self.status.stringValue = L.text("錄製已儲存。", "Recording saved.")
                            break
                        } catch { panel.message = L.saveError }
                    }
                } else { self.status.stringValue = error ?? L.cancelled }
            }
            self.recording = session
            Task {
                do { try await session.begin(area) }
                catch { session.end(cancelled: true, message: L.captureError) }
            }
        }
        regionCapture = picker
        window.orderOut(nil)
        picker.begin(.area, lastArea: nil)
    }
}
