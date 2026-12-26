import AppKit
import Carbon

@MainActor final class CaptureHotKeys {
    private var hotKeys: [UInt32: EventHotKeyRef] = [:]
    private var hotKeyHandler: EventHandlerRef?
    private var onCapture: ((CaptureMode) -> Void)?

    func available(_ mode: CaptureMode) -> Bool { hotKeys[UInt32(mode.rawValue)] != nil }

    // Never leave a partially applied set when another app owns a requested shortcut.
    func replace(_ previous: CaptureSettings, with next: CaptureSettings) -> CaptureMode? {
        let registered = CaptureMode.allCases.filter(available)
        install(next)
        let failed = CaptureMode.allCases.first { mode in
            next[mode].enabled && !available(mode) &&
                (previous[mode] != next[mode] || registered.contains(mode))
        }
        if failed != nil { install(previous) }
        return failed
    }

    func unregister() {
        for key in hotKeys.values { UnregisterEventHotKey(key) }
        hotKeys.removeAll()
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
        hotKeyHandler = nil
        onCapture = nil
    }

    func register(_ settings: CaptureSettings, onCapture: @escaping (CaptureMode) -> Void) {
        self.onCapture = onCapture
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard result == noErr, pressed.signature == 0x53534E50, let mode = CaptureMode(rawValue: Int(pressed.id)) else {
                return OSStatus(eventNotHandledErr)
            }
            let keys = Unmanaged<CaptureHotKeys>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { keys.onCapture?(mode) }
            return noErr
        }, 1, &eventType, context, &hotKeyHandler)
        guard installed == noErr else { return }
        install(settings)
    }

    private func install(_ settings: CaptureSettings) {
        guard hotKeyHandler != nil, settings.valid else { return }
        for key in hotKeys.values { UnregisterEventHotKey(key) }
        hotKeys.removeAll()
        for mode in CaptureMode.allCases where settings[mode].enabled {
            let shortcut = settings[mode]
            let code = CaptureShortcut.codes[shortcut.key]
            let modifiers = CaptureShortcut.modifiers[shortcut.modifier].1
            let id = UInt32(mode.rawValue)
            var key: EventHotKeyRef?
            let identifier = EventHotKeyID(signature: 0x53534E50, id: id)
            if RegisterEventHotKey(UInt32(code), UInt32(modifiers), identifier,
                                   GetApplicationEventTarget(), 0, &key) == noErr {
                hotKeys[id] = key
            }
        }
    }
}
