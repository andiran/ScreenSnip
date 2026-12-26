
// Combined with AppController.swift by run.sh to exercise private editor state.
extension AppController {
    func checkEditorCopy(_ image: CGImage) throws {
        configureWindow()
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "interfaceLanguage")
        defer { defaults.set(previous, forKey: "interfaceLanguage") }
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        for language in [InterfaceLanguage.taiwan, .english] {
            language.save()
            refreshToolbarLabels()
            window.contentView?.layoutSubtreeIfNeeded()
            for button in [captureButton, copyButton, saveButton] {
                precondition(button.imagePosition == .imageLeading && button.image != nil)
                precondition(button.frame.width + 1 >= button.intrinsicContentSize.width)
            }
            for button in [openButton, undoButton, redoButton, pinButton, fullButton, textButton, privacyButton, exportButton] {
                precondition(button.title.isEmpty && button.imagePosition == .imageOnly && button.toolTip != nil)
            }
        }
        print("PASS: English and Chinese toolbar labels at minimum window width")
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
    }
}
