
// Combined with AppController.swift by run.sh to exercise private editor state.
extension AppController {
    func checkToolbarLayout() {
        let content = window.contentView!
        let originalDelay = settings.delay
        defer {
            settings.delay = originalDelay
            configureToolbarMenus()
            window.appearance = nil
            tool = .solid
        }
        precondition(window.minSize == CGSize(width: 780, height: 460))
        for language in [InterfaceLanguage.taiwan, .english] {
            language.save()
            refreshToolbarLabels()
            annotationBar.refreshLanguage()
            fit.title = L.fit
            fitWidth.title = L.width
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                window.appearance = NSAppearance(named: appearance)
                for delay in [0, 10] {
                    settings.delay = delay
                    configureToolbarMenus()
                    for width: CGFloat in [780, 919, 920, 960] {
                        window.setFrame(NSRect(origin: window.frame.origin, size: CGSize(width: width, height: 460)), display: true)
                        for item in EditorTool.allCases {
                            tool = item
                            if item == .select { annotationBar.update(tool: item, editable: true, selected: true) }
                            content.layoutSubtreeIfNeeded()
                            // A stack can fit every button by expanding the content beyond the actual window.
                            let available = window.contentRect(forFrameRect: window.frame).width
                            precondition(available == width && content.bounds.width <= available + 0.5,
                                         "Toolbar overflow: \(language) \(item) \(delay)s \(content.bounds.width) / \(width)")
                            let styles = annotationBar.view.arrangedSubviews.filter { !$0.isHidden }
                            let top: [NSView] = [captureButton, captureOptions, undoButton, redoButton]
                                + styles + [advanced, copyButton, saveButton]
                            let bottom: [NSView] = [sidebarButton, smaller, zoomLabel, larger, fitWidth, fit]
                            for row in [top, bottom] {
                                var right: CGFloat = 0
                                let center = row[0].convert(row[0].bounds, to: content).midY
                                for control in row {
                                    let box = control.convert(control.bounds, to: content)
                                    precondition(control.window === window && !control.isHiddenOrHasHiddenAncestor)
                                    precondition(box.width > 0 && box.minX >= right - 0.5 && box.maxX <= available)
                                    precondition(box.minY <= center && center <= box.maxY)
                                    if !(control is NSColorWell) {
                                        precondition(box.width + 1 >= control.intrinsicContentSize.width, "Clipped control")
                                    }
                                    right = box.maxX
                                }
                            }
                        }
                        for button in [captureButton, copyButton, saveButton] {
                            precondition(!button.title.isEmpty && button.image != nil)
                            precondition(button.imagePosition == (width < 920 ? .noImage : .imageLeading))
                        }
                        for button in [undoButton, redoButton] {
                            precondition(button.title.isEmpty && button.imagePosition == .imageOnly && button.toolTip != nil)
                        }
                    }
                }
            }
        }
        print("PASS: toolbar and zoom fit actual window in both languages, appearances and delay states")
    }

    func checkScrollingMenus() {
        let previousMenu = NSApp.mainMenu
        let previousItem = statusItem
        defer {
            if previousItem == nil, let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
            NSApp.mainMenu = previousMenu
        }
        func modes(_ menu: NSMenu) -> [Int] {
            menu.items.filter { $0.action == #selector(startRecording(_:)) }.map(\.tag)
        }
        for language in [InterfaceLanguage.taiwan, .english] {
            language.save()
            configureMenus()
            let file = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == L.file }!
            for menu in [captureOptions.menu!, statusItem!.menu!, file] {
                precondition(modes(menu) == [RecordMode.scroll.rawValue], "Scrolling capture missing or duplicated")
                let index = menu.items.firstIndex { $0.action == #selector(startRecording(_:)) }!
                let item = menu.items[index]
                precondition(item.title == RecordMode.scroll.label + "…" && item.target === self)
                precondition(menu.items[index - 1].isSeparatorItem && validateMenuItem(item))
            }
            let workspaceItems = NSMenu()
            populateWorkspace(workspaceItems)
            precondition(modes(workspaceItems) == [RecordMode.gif.rawValue, RecordMode.movie.rawValue])

            // Open the prompt from the toolbar item, confirm its mode, then cancel before any capture.
            var prompted = false
            let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
                MainActor.assumeIsolated {
                    func texts(_ view: NSView) -> [String] {
                        ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(texts)
                    }
                    prompted = NSApp.modalWindow?.contentView.map { texts($0).contains(RecordMode.scroll.label) } ?? false
                    NSApp.stopModal(withCode: .alertSecondButtonReturn)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            startRecording(captureOptions.menu!.items.first { $0.action == #selector(startRecording(_:)) }!)
            precondition(prompted && regionCapture == nil && recording == nil && !prompting)
        }
        print("PASS: scrolling capture is in all three capture menus, not the recording submenu, and opens its prompt")
    }

    func checkEditorCopy(_ image: CGImage) throws {
        configureWindow()
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "interfaceLanguage")
        defer { defaults.set(previous, forKey: "interfaceLanguage") }
        checkToolbarLayout()
        checkScrollingMenus()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func respond(_ response: NSApplication.ModalResponse, keypad: Bool = false) {
            let timer = Timer(timeInterval: 0.65, repeats: false) { _ in
                MainActor.assumeIsolated {
                    precondition(NSApp.modalWindow != nil)
                    if response == .alertFirstButtonReturn, let panel = NSApp.modalWindow {
                        guard let button = panel.defaultButtonCell?.controlView as? NSButton else {
                            preconditionFailure("Missing default copy button")
                        }
                        precondition(button.title == "Copy Only")
                        let key = keypad ? "\u{3}" : "\r"
                        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                            context: nil, characters: key, charactersIgnoringModifiers: key,
                            isARepeat: false, keyCode: keypad ? 76 : 36)!
                        NSApp.postEvent(event, atStart: true)
                    } else {
                        NSApp.stopModal(withCode: response)
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
        }
        preferences.copy = .ask
        let pending = RedactionImage(image)
        try pending.apply(.solid, inside: CGRect(x: 2, y: 2, width: 10, height: 10))
        screenshot = pending
        for capture in [false, true] {
            let current = RedactionImage(image, isCapture: capture)
            try current.apply(.solid, inside: CGRect(x: 2, y: 2, width: 10, height: 10))
            screenshot = current
            updateControls()
            window.orderFront(nil)
            precondition(window.isVisible)
            let count = board.changeCount
            respond(.alertSecondButtonReturn)
            try confirmAndCopy(current, rendered: capture ? image : nil, to: board)
            precondition(window.isVisible && screenshot === current && documents.count == 2)
            precondition(board.changeCount == count && !prompting)
            respond(.alertFirstButtonReturn, keypad: capture)
            let timeout = Timer(timeInterval: 3, repeats: false) { _ in
                MainActor.assumeIsolated { NSApp.abortModal() }
            }
            RunLoop.main.add(timeout, forMode: .modalPanel)
            defer { timeout.invalidate() }
            try confirmAndCopy(current, rendered: capture ? image : nil, to: board)
            timeout.invalidate()
            precondition(window.isVisible && screenshot === current && documents.count == 2)
            precondition(current.canUndo && !prompting && board.changeCount != count)
            let expected = try (capture ? RedactionImage(image) : current).pngData()
            precondition(board.data(forType: .png) == expected)
            let copiedCount = board.changeCount
            respond(.alertThirdButtonReturn)
            try confirmAndCopy(current, rendered: capture ? image : nil, to: board)
            precondition(board.changeCount != copiedCount && board.data(forType: .png) != nil)
            precondition(!window.isVisible && documents.count == 1)
            window.orderFront(nil)
            precondition(screenshot === pending && pending.canUndo && canvas.image === pending.image)
        }
        respond(.alertThirdButtonReturn)
        try confirmAndCopy(pending, to: board)
        precondition(!window.isVisible && documents.isEmpty && canvas.image == nil)
        print("PASS: cancel preserves clipboard and editor, Return copies only and retains edits, copy and delete hides editor, clears only current image and preserves background edits")

        let suite = UUID().uuidString
        let settings = UserDefaults(suiteName: suite)!
        defer { settings.removePersistentDomain(forName: suite) }
        let fresh = EditorPreferences.load(settings)
        precondition(fresh.copy == .keep && fresh.preview == .cropOnly)
        settings.set(0, forKey: "editorCopy")
        settings.set(false, forKey: "skipEditPreview")
        let legacy = EditorPreferences.load(settings)
        precondition(legacy.copy == .ask && legacy.preview == .all)
        settings.set(true, forKey: "skipEditPreview")
        precondition(EditorPreferences.load(settings).preview == .off)
        preferences = EditorPreferences(copy: .keep, save: .keep, preview: .off, magnification: 8)
        preferences.store(settings)
        let loaded = EditorPreferences.load(settings)
        precondition(loaded.copy == .keep && loaded.save == .keep && loaded.preview == .off && loaded.magnification == 8)
        let first = RedactionImage(image)
        screenshot = first
        restoreView(DocumentViewState(tool: .blur, scale: .manual(3)), reveal: true)
        let rect = CGRect(x: 2, y: 2, width: 10, height: 10)
        for effect in EditorTool.effects {
            let preview = try EditPreview(first, area: rect, tool: effect, mask: mask)
            precondition(preview.region == rect && !first.canUndo)
            if effect == .crop {
                respond(.alertSecondButtonReturn)
                precondition(preview.run() == nil && !first.canUndo)
            }
        }
        print("PASS: editor preferences and non-destructive effect previews")
        try first.apply(.solid, inside: rect)
        let second = RedactionImage(image, isCapture: true)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        precondition(!saveCapture(second, to: folder.appendingPathComponent("missing.png")))
        precondition(screenshot === second && window.isVisible && documents.count == 2)
        try second.apply(.solid, inside: rect)
        selectDocument(0)
        guard case .manual(3) = scaleMode, tool == .blur else { preconditionFailure("Lost document state") }
        precondition(workspace.trimUndo(limit: second.historyBytes) == 1)
        precondition(!first.canUndo && second.canUndo && screenshot === first)
        print("PASS: failed quick save recovery, independent tools and zoom, oldest undo evicted first")
        try confirmAndCopy(first, to: board)
        precondition(screenshot === first && window.isVisible)
        let url = folder.appendingPathExtension("png")
        defer { try? FileManager.default.removeItem(at: url) }
        finishSave(first, to: url)
        precondition(screenshot === first && FileManager.default.fileExists(atPath: url.path))
        preferences.save = .hide
        finishSave(first, to: url)
        precondition(!window.isVisible && screenshot === second && second.canUndo)
        preferences.copy = .discard
        try confirmAndCopy(second, to: board)
        precondition(documents.isEmpty)
        print("PASS: copy and save preferences preserve background documents")

        let images = (0..<5).map { _ in RedactionImage(image) }
        for doc in images { screenshot = doc }
        restoreView(DocumentViewState(), reveal: true)
        strip.select?(0, [])
        strip.select?(2, .command)
        precondition(workspace.selected == IndexSet([0, 2]) && screenshot === images[2])
        strip.select?(2, .command)
        precondition(workspace.selected == IndexSet(integer: 0) && screenshot === images[0])
        strip.select?(2, .shift)
        strip.select?(4, [.command, .shift])
        precondition(workspace.selected == IndexSet(integersIn: 0...4))
        strip.select?(2, .shift)
        let menu = thumbnailMenu(1)!
        precondition(menu.items.first?.action == #selector(copyImage) && menu.items[1].action == #selector(save))
        precondition(menu.items.last?.action == #selector(deleteSelected) && screenshot === images[1])
        precondition(workspace.selected == IndexSet(integersIn: 0...2))
        print("PASS: thumbnail selection toggles, anchored ranges and context menu targeting")
        respond(.abort)
        deleteSelected()
        precondition(documents.count == 5 && workspace.selected.count == 3 && screenshot === images[1])
        respond(.alertSecondButtonReturn)
        deleteSelected()
        precondition(documents.count == 2 && screenshot === images[3] && workspace.selected.count == 1)
        print("PASS: cancelling batch removal keeps every document, confirmation selects next survivor")
        respond(.alertSecondButtonReturn)
        strip.close?(1)
        precondition(documents.count == 2 && screenshot === images[3])
        respond(.alertThirdButtonReturn)
        strip.close?(1)
        precondition(documents.count == 1 && screenshot === images[3])
        screenshot = RedactionImage(image)
        screenshot?.markExported()
        restoreView(DocumentViewState(), reveal: true)
        configureMenus()
        let file = NSApp.mainMenu!.items.first { $0.submenu?.title == L.file }!.submenu!
        let shortcut = file.items.first { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == .command }
        precondition(shortcut?.action == #selector(closeActive))
        strip.select?(0, .command)
        strip.select?(1, [.shift])
        precondition(workspace.selected.count == 2)
        closeActive()
        precondition(documents.count == 1 && screenshot === images[3])
        images[3].markExported()
        closeActive()
        precondition(documents.isEmpty && !window.isVisible)
        print("PASS: targeted thumbnail close, Command-W closes only current, previous fallback and last close")
    }
}

// Opt in to the full 96 MP workload. Simulate dispatch events only in this process.
extension AppController {
    func checkPressure(_ seed: CGImage) throws {
        configureWindow()
        var strips: [CGImage] = []
        for _ in 0..<24 {
            guard let ctx = CGContext(data: nil, width: 2000, height: 2000, bitsPerComponent: 8,
                                      bytesPerRow: 8000, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ImageError.rendering }
            ctx.draw(seed, in: CGRect(x: 0, y: 0, width: 2000, height: 2000))
            strips.append(ctx.makeImage()!)
        }
        let pages = try Stitch.verticalPages(&strips)
        precondition(strips.isEmpty && pages.count == 4 && pages.allSatisfy { $0.height == 12000 })
        openPages(pages, capture: true)
        let ids = documents.map(ObjectIdentifier.init)
        precondition(documents.count == 4 && active == 0)
        let band = CGRect(x: 0, y: 0, width: 2000, height: 4000)
        let mib = 1024 * 1024
        func bytes() -> Int { documents.reduce(0) { $0 + $1.historyBytes } }
        for i in documents.indices {
            selectDocument(i)
            for effect in [Effect.blur, .solid, .mosaic] {
                try documents[i].apply(effect, inside: band)
                updateControls()
                precondition(bytes() <= 256 * mib)
            }
        }
        let before = bytes()
        precondition(before > 224 * mib && before <= 256 * mib)
        history.enable(true)
        history.record(seed)
        scanCache = PrivacyScan.Cache(contentID: documents[3].contentID, detect: false, result: PrivacyScan())
        selectDocument(2)
        precondition(scanCache == nil)
        selectDocument(3)
        scanCache = PrivacyScan.Cache(contentID: documents[3].contentID, detect: true, result: PrivacyScan())
        handlePressure(.warning)
        precondition(scanCache == nil && underMemoryPressure)
        precondition(history.images.isEmpty && bytes() <= 32 * mib)
        handlePressure(.critical)
        try documents[3].apply(.solid, inside: band)
        updateControls()
        let during = bytes()
        precondition(during > 0 && during <= 32 * mib && documents[3].canUndo)
        handlePressure(.normal)
        precondition(!underMemoryPressure)
        try documents[3].apply(.solid, inside: band)
        updateControls()
        precondition(bytes() > 32 * mib && ids == documents.map(ObjectIdentifier.init) && active == 3)
        print("PASS: 96 MP, four pages, 14 edits, undo bytes before/during/after simulated pressure", before, during, bytes())
        clearDocument()
        window.orderOut(nil)
    }
}

extension AppController {
    func checkRelease223(_ seed: CGImage) throws {
        configureWindow()
        func waitUntil(_ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(15)
            while !done() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            precondition(done())
        }
        func answer(_ code: NSApplication.ModalResponse) {
            let timer = Timer(timeInterval: 0.25, repeats: false) { _ in
                MainActor.assumeIsolated { NSApp.stopModal(withCode: code) }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
        }
        preferences = EditorPreferences()
        let choices = (0..<300).map { i in
            PrivacyScan.Finding(category: .email, rect: CGRect(x: i % 90, y: 2, width: 8, height: 8))
        }
        let rows = PrivacyRows(choices, image: seed)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 490, height: 340))
        scroll.documentView = rows.table
        rows.table.reloadData()
        scroll.layoutSubtreeIfNeeded()
        precondition(rows.table.numberOfRows == 300 && rows.selected.count == 300)
        precondition(rows.table.view(atColumn: 0, row: 299, makeIfNecessary: false) == nil)
        func checkbox(_ index: Int) -> NSButton {
            rows.table.scrollRowToVisible(index)
            let view = rows.table.view(atColumn: 0, row: index, makeIfNecessary: true)!
            return view.subviews.compactMap { $0 as? NSButton }.first!
        }
        checkbox(0).performClick(nil)
        checkbox(299).performClick(nil)
        precondition(checkbox(0).state == .off && rows.selected == choices.dropFirst().dropLast().map(\.rect))
        print("PASS: 300 lazy previews, first and last checkbox state across scrolling")
        let scanDoc = RedactionImage(seed)
        screenshot = scanDoc
        restoreView(DocumentViewState(), reveal: true)
        let area = CGRect(x: 2, y: 2, width: 12, height: 10)
        let result = PrivacyScan(text: "demo", findings: [.init(category: .email, rect: area)])
        scanCache = PrivacyScan.Cache(contentID: scanDoc.contentID, detect: true, result: result)
        for response in [NSApplication.ModalResponse.alertSecondButtonReturn, .alertFirstButtonReturn] {
            answer(response)
            scanPrivacy()
            precondition(scanning && !copyButton.isEnabled && !sidebarButton.isEnabled)
            waitUntil { !self.scanning }
            precondition(copyButton.isEnabled && sidebarButton.isEnabled)
            if response == .alertSecondButtonReturn {
                precondition(!scanDoc.canUndo && scanCache != nil)
            } else {
                let reference = RedactionImage(seed)
                try reference.redact([area], color: mask)
                precondition(scanCache == nil && pixels(scanDoc.image) == pixels(reference.image))
                try scanDoc.undo()
                precondition(pixels(scanDoc.image) == pixels(seed))
            }
        }
        workspace.clear()
        print("PASS: scan controls, cancel, background batch pixels and undo")
        if CommandLine.arguments.contains("--vision") {
            // Escape after taking over background work, during the whole-image pass, then during an extra region.
            let page = LayoutFixture.fonts()[0]().image
            for region in [-1, 0, 2] {
                let document = RedactionImage(page)
                screenshot = document
                restoreView(DocumentViewState(), reveal: true)
                let revision = document.contentID
                if region < 0 {
                    preparation.schedule(document, monitor: false, allowed: { true }) { _ in preconditionFailure() }
                    waitUntil { self.preparation.isRunning }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                    precondition(preparation.isRunning)
                }
                region > 0 ? scanPrivacy() : scanText()
                precondition(scanning && status.stringValue == L.scanning)
                if region > 0 { waitUntil { self.status.stringValue == L.scanning(region, of: 8) } }
                else { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
                // Both languages must show the hint in full at the minimum window size.
                let frame = window.frame, message = status.stringValue
                window.setContentSize(window.minSize)
                for text in ["正在補掃 26/26… 按 Esc 取消", "Scanning region 26 of 26… Esc cancels", L.scanCancelled,
                             "Analysis cancelled. The image is unchanged."] {
                    status.stringValue = text
                    window.contentView!.layoutSubtreeIfNeeded()
                    precondition(status.frame.width >= status.intrinsicContentSize.width, "Truncated: \(text)")
                }
                status.stringValue = message
                window.setFrame(frame, display: true)
                let start = Date()
                precondition(window.onShortcut?("\u{1b}") == true && status.stringValue == L.cancellingScan)
                waitUntil { !self.scanning }
                let elapsed = Date().timeIntervalSince(start)
                precondition(elapsed < 3 && status.stringValue == L.scanCancelled)
                precondition(scanControl == nil && scanCache == nil && !document.canUndo && document.contentID == revision)
                precondition(copyButton.isEnabled && sidebarButton.isEnabled)
                print("Cancel latency ms", region, Int(elapsed * 1000))
                // Late progress must not replace the message.
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                precondition(status.stringValue == L.scanCancelled)
            }
            workspace.clear()
            print("PASS: Escape stops a scan, reports progress and leaves the image unchanged")
        }
        let quick = RedactionImage(seed)
        screenshot = quick
        restoreView(DocumentViewState(), reveal: true)
        let expected = RedactionImage(seed)
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        var stages = [pixels(seed)]
        let originalMask = mask
        for (x, color) in [(2, MaskColor.black), (20, MaskColor(0xff0000)), (24, MaskColor.black)] {
            let rect = CGRect(x: x, y: 2, width: 12, height: 10)
            mask = color
            canvas.onSelection?(rect)
            precondition(processing && !copyButton.isEnabled && !saveButton.isEnabled)
            try expected.apply(.solid, inside: rect, color: color)
            stages.append(pixels(expected.image))
        }
        let beforeCopy = clipboard.changeCount
        try confirmAndCopy(quick, to: clipboard)
        precondition(clipboard.changeCount == beforeCopy)
        mask = originalMask
        waitUntil { !self.processing }
        precondition(copyButton.isEnabled && saveButton.isEnabled && tool == .solid)
        try confirmAndCopy(quick, to: clipboard)
        let expectedPNG = try expected.pngData()
        precondition(clipboard.data(forType: .png) == expectedPNG && screenshot === quick)
        for stage in stages.dropLast().reversed() {
            try quick.undo()
            precondition(pixels(quick.image) == stage)
        }
        for stage in stages.dropFirst() {
            try quick.redo()
            precondition(pixels(quick.image) == stage)
        }
        print("PASS: rapid overlapping solid masks retain order, colors, individual undo/redo and copied pixels")

        // Finishing a previous edit must not clear a drag already in progress.
        let center = CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
        let end = CGPoint(x: center.x + 20, y: center.y + 20)
        applyEffect(CGRect(x: 1, y: 20, width: 10, height: 5))
        canvas.begin(at: center, clicks: 1)
        canvas.change(at: end)
        waitUntil { !self.processing }
        canvas.finish(at: end)
        precondition(processing)
        waitUntil { !self.processing }
        print("PASS: a second drag survives completion of the previous mask")

        let small = CGRect(x: 5, y: 6, width: 4, height: 4)
        let limited = RedactionImage(seed, byteLimit: 256)
        screenshot = limited
        restoreView(DocumentViewState(), reveal: true)
        applyEffect(small)
        applyEffect(CGRect(x: 10, y: 10, width: 20, height: 20))
        applyEffect(small.offsetBy(dx: 50, dy: 0))
        answer(.alertSecondButtonReturn)
        waitUntil { !self.processing }
        let reference = RedactionImage(seed)
        try reference.apply(.solid, inside: small, color: mask)
        try reference.apply(.solid, inside: small.offsetBy(dx: 50, dy: 0), color: mask)
        precondition(pixels(limited.image) == pixels(reference.image))
        print("PASS: cancelling a queued oversized preview preserves the other masks")

        applyEffect(small)
        applyEffect(CGRect(x: -5, y: 0, width: 2, height: 2))
        waitUntil { !self.processing }
        precondition(status.stringValue == L.maskInterrupted)
        applyEffect(small.offsetBy(dx: 80, dy: 0))
        waitUntil { !self.processing }
        try reference.apply(.solid, inside: small.offsetBy(dx: 80, dy: 0), color: mask)
        precondition(pixels(limited.image) == pixels(reference.image))
        print("PASS: failed queued mask reports interruption and permits retry")

        applyEffect(small)
        canvas.begin(at: center, clicks: 1)
        canvas.change(at: end)
        precondition(window.onShortcut?("\u{1b}") == true)
        canvas.finish(at: end)
        precondition(pendingMasks.isEmpty)
        applyEffect(small.offsetBy(dx: 35, dy: 0))
        let replacement = RedactionImage(seed)
        screenshot = replacement
        waitUntil { !self.processing }
        precondition(pendingMasks.isEmpty && !replacement.canUndo && pixels(replacement.image) == pixels(seed))
        screenshot = nil
        print("PASS: Escape cancels the active drag and queued edits never cross documents")
        history.enable(true)
        let originals = try (0..<4).map { _ in try Stitch.combine([seed]) }
        for image in originals {
            history.record(image)
            screenshot = RedactionImage(image, isCapture: true)
        }
        restoreView(DocumentViewState(), reveal: true)
        answer(.alertThirdButtonReturn)
        closeActive()
        precondition(history.images.count == 4 && documents.count == 3)
        answer(.alertFirstButtonReturn)
        deleteSelected()
        precondition(history.images.count == 4 && documents.count == 3)
        answer(.alertSecondButtonReturn)
        deleteSelected()
        precondition(history.images.count == 3 && documents.count == 2)
        selectDocument(0, modifiers: .command)
        answer(.alertSecondButtonReturn)
        deleteSelected()
        precondition(documents.isEmpty && history.images.count == 1 && history.images[0] === originals[3])
        print("PASS: close and cancel retain originals, individual and batch delete forget only matching history")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        openPages([seed,seed], capture: true)
        let other = documents[0]
        openPages([seed,seed,seed], capture: true)
        let page = screenshot!
        let name = PageExport.name(page.page!)
        let first = folder.appendingPathComponent(name)
        let sentinel = Data("original".utf8)
        try sentinel.write(to: first)
        saveGroup(page, to: folder)
        saveGroup(page, to: folder)
        selectDocument(0)
        precondition(processing && screenshot === page)
        waitUntil { !self.processing }
        let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let original = try Data(contentsOf: first)
        precondition(original == sentinel && contents.count == 4 && name.hasSuffix("_01.png"))
        precondition(!other.isExported && documents.suffix(3).allSatisfy { $0.isExported })
        for file in contents where file != name {
            let reopened = try ImageInput.file(folder.appendingPathComponent(file)).decode()
            precondition(pixels(reopened) == pixels(seed))
        }
        let failed = PageExport.batch([page.snapshot(), RedactionImage(seed)], in: folder)
        guard case .success = failed[0], case .failure = failed[1] else { preconditionFailure("Partial export") }
        print("PASS: group boundaries, unique names, duplicate request blocked, PNG readback and partial failure")

        let large = try Stitch.combine(Array(repeating: seed, count: 150))
        let bottom = CGRect(x: 1, y: 15000, width: 100, height: 200)
        let edgeDialog = try EditPreview(RedactionImage(large), area: bottom, tool: .solid, mask: .black)
        precondition(edgeDialog.region == bottom)
        let box = CGRect(x: 0, y: 120, width: seed.width, height: 15000)
        for effect in EditorTool.effects {
            let doc = RedactionImage(large)
            let reference = doc.snapshot()
            try effect.apply(to: reference, inside: box, color: .black)
            let dialog = try EditPreview(doc, area: box, tool: effect, mask: .black)
            let deadline = Date().addingTimeInterval(15)
            let ready = Timer(timeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated {
                    if dialog.prepared != nil { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
                    else if Date() > deadline { NSApp.abortModal() }
                }
            }
            RunLoop.main.add(ready, forMode: .modalPanel)
            let response = dialog.run()
            ready.invalidate()
            guard let (prepared, _) = response else { preconditionFailure("Preview did not finish for \(effect)") }
            precondition(!doc.canUndo)
            doc.acceptEdit(prepared)
            let expected = try reference.pngData(), actual = try doc.pngData()
            precondition(actual == expected && doc.image === prepared.image)
            try doc.undo()
            precondition(doc.image.height == large.height)
            try doc.redo()
            let redone = try doc.pngData()
            precondition(redone == expected)
        }
        print("PASS: full-resolution modal preview, approved PNG and redo match for four tools on 15,450 rows")
        screenshot = RedactionImage(large)
        restoreView(DocumentViewState(tool: .blur), reveal: true)
        preferences.preview = .off
        applyEffect(box)
        applyEffect(box)
        precondition(processing)
        waitUntil { !self.processing }
        let edited = screenshot!
        try edited.undo()
        precondition(!edited.canUndo)
        preferences.save = .keep
        let output = folder.appendingPathComponent("saved.png")
        finishSave(edited, to: output)
        waitUntil { !self.processing }
        let decoded = try ImageInput.file(output).decode()
        precondition(edited.isExported && decoded.height == large.height)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        preferences.copy = .keep
        try confirmAndCopy(edited, to: board)
        waitUntil { !self.processing }
        let fileData = try Data(contentsOf: output)
        precondition(board.data(forType: .png) == fileData)
        let recovered = RedactionImage(large, isCapture: true)
        processCapture(recovered, destination: folder.appendingPathComponent("missing/fail.png"), restoreEditor: false)
        waitUntil { !self.processing }
        precondition(screenshot === recovered && documents.contains { $0 === edited })
        clearDocument()
        window.orderOut(nil)
        print("PASS: background editing, duplicate edit prevention, large PNG save and private copy")
    }
}
