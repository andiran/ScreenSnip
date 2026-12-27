import AppKit

struct EditorPreferences {
    enum Copy: Int { case ask, keep, discard }
    enum Save: Int { case close, keep, hide }
    static let magnifications = [0, 2, 4, 8]
    var copy = Copy.ask
    var save = Save.close
    var preview = true
    var magnification = 4

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        var value = Self()
        value.copy = Copy(rawValue: defaults.integer(forKey: "editorCopy")) ?? .ask
        value.save = Save(rawValue: defaults.integer(forKey: "editorSave")) ?? .close
        value.preview = !defaults.bool(forKey: "skipEditPreview")
        if let zoom = defaults.object(forKey: "selectionZoom") as? Int, magnifications.contains(zoom) {
            value.magnification = zoom
        }
        return value
    }

    func store(_ defaults: UserDefaults = .standard) {
        defaults.set(copy.rawValue, forKey: "editorCopy")
        defaults.set(save.rawValue, forKey: "editorSave")
        defaults.set(!preview, forKey: "skipEditPreview")
        defaults.set(magnification, forKey: "selectionZoom")
    }
}

@MainActor enum CopyPrompt {
    static func choose(_ mode: EditorPreferences.Copy) -> NSApplication.ModalResponse {
        if mode == .keep { return .alertFirstButtonReturn }
        if mode == .discard { return .alertThirdButtonReturn }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.text("要如何複製目前圖片？", "How would you like to copy this image?")
        alert.informativeText = L.text(
            "「只複製」會保留圖片，讓你繼續編輯。\n「複製並刪除」會在複製成功後關閉編輯器，清除目前圖片、復原紀錄及對應的截圖歷史，且無法復原。其他文件和磁碟上的原始檔會保留。",
            "Copy Only keeps the image open for editing.\nCopy and Delete closes the editor and permanently removes this image, its undo history and its capture history entry after copying. Other documents and files on disk are kept.")
        alert.addButton(withTitle: L.text("只複製", "Copy Only")).keyEquivalent = "\r"
        alert.addButton(withTitle: L.text("不要", "Cancel")).keyEquivalent = "\u{1b}"
        let confirm = alert.addButton(withTitle: L.text("複製並刪除", "Copy and Delete"))
        confirm.hasDestructiveAction = true
        let panel = alert.window
        return {
            // Scope Return and keypad Enter to this alert, including when a button has focus.
            let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.window === panel, NSApp.modalWindow === panel,
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                      event.keyCode == 36 || event.keyCode == 76 else { return event }
                if !event.isARepeat { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
                return nil
            }
            defer { if let monitor { NSEvent.removeMonitor(monitor) } }
            return alert.runModal()
        }()
    }
}
