import AppKit
import Carbon

enum CaptureMode: Int, CaseIterable {
    case area = 1, screen, window, lastArea

    var title: String {
        switch self {
        case .area: return L.area
        case .screen: return L.screen
        case .window: return L.text("擷取視窗", "Capture Window")
        case .lastArea: return L.text("重複上次範圍", "Repeat Last Area")
        }
    }
}

enum CaptureAction: String, Codable, CaseIterable {
    case edit, copy, pin, save

    var title: String {
        switch self {
        case .edit: return L.openEditor
        case .copy: return L.text("直接複製", "Copy Immediately")
        case .pin: return L.text("直接釘選", "Pin Immediately")
        case .save: return L.saveAs
        }
    }
}

struct CaptureShortcut: Codable, Hashable {
    static let modifiers: [(String, Int)] = [
        ("⌃⇧", controlKey | shiftKey), ("⌃⌥", controlKey | optionKey),
        ("⌥⇧", optionKey | shiftKey), ("⌥⌘", optionKey | cmdKey),
        ("⌃⌘", controlKey | cmdKey), ("⇧⌘", shiftKey | cmdKey),
        ("⌃⌥⇧", controlKey | optionKey | shiftKey), ("⌃⌥⌘", controlKey | optionKey | cmdKey)
    ]
    static let keys = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
    static let codes = [
        kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
        kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
        kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
        kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V,
        kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z
    ]
    var modifier = 0
    var key: Int
    var enabled: Bool { key >= 0 }
    var title: String { enabled ? Self.modifiers[modifier].0 + Self.keys[key] : L.off }
}

struct CaptureSettings: Codable, Equatable {
    static let delays = [0, 3, 5, 10]
    var delay = 0
    var action = CaptureAction.edit
    var shortcuts = [2, 3, 4, 5].map { CaptureShortcut(key: $0) }

    subscript(_ mode: CaptureMode) -> CaptureShortcut { shortcuts[mode.rawValue - 1] }
    var valid: Bool {
        let active = shortcuts.filter(\.enabled)
        return Self.delays.contains(delay) && shortcuts.count == CaptureMode.allCases.count &&
            shortcuts.allSatisfy { CaptureShortcut.modifiers.indices.contains($0.modifier) &&
                ($0.key == -1 || CaptureShortcut.keys.indices.contains($0.key)) } &&
            Set(active).count == active.count
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "captureSettings"),
              let settings = try? JSONDecoder().decode(Self.self, from: data),
              settings.valid else { return Self() }
        return settings
    }

    func save(_ defaults: UserDefaults = .standard) {
        if valid, let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "captureSettings") }
    }
}

// Keep the previous selection only for this launch, in display-local points.
struct CaptureArea: Equatable {
    let displayID: CGDirectDisplayID
    let size: CGSize
    let scale: CGFloat
    let rect: CGRect

    func matches(displayID: CGDirectDisplayID, size: CGSize, scale: CGFloat) -> Bool {
        self.displayID == displayID && self.size == size && self.scale == scale &&
            rect.width >= 2 && rect.height >= 2 && CGRect(origin: .zero, size: size).contains(rect)
    }
}

@MainActor final class CaptureSettingsDialog: NSObject {
    private let delay = NSPopUpButton()
    private let action = NSPopUpButton()
    private let modifiers = CaptureMode.allCases.map { _ in NSPopUpButton() }
    private let keys = CaptureMode.allCases.map { _ in NSPopUpButton() }
    private let copyMode = NSPopUpButton()
    private let saveMode = NSPopUpButton()
    private let magnifier = NSPopUpButton()
    private let preview = NSPopUpButton()
    private let grid: NSGridView

    override init() {
        delay.addItems(withTitles: CaptureSettings.delays.map(L.delayTitle))
        action.addItems(withTitles: CaptureAction.allCases.map(\.title))
        var rows: [[NSView]] = [
            [NSTextField(labelWithString: L.delay), delay, NSView()],
            [NSTextField(labelWithString: L.afterCapture), action, NSView()]
        ]
        for (i, mode) in CaptureMode.allCases.enumerated() {
            modifiers[i].addItems(withTitles: CaptureShortcut.modifiers.map { $0.0 })
            keys[i].addItems(withTitles: [L.off] + CaptureShortcut.keys)
            rows.append([NSTextField(labelWithString: mode.title), modifiers[i], keys[i]])
        }
        copyMode.addItems(withTitles: [L.text("每次詢問", "Always Ask"), L.text("只複製", "Copy Only"),
                                       L.text("複製並刪除（不再詢問）", "Copy and Delete Without Asking")])
        saveMode.addItems(withTitles: [L.text("關閉目前文件", "Close Document"), L.text("繼續編輯", "Keep Editing"),
                                       L.text("關閉文件並隱藏編輯器", "Close Document and Hide Editor")])
        preview.addItems(withTitles: [L.text("僅裁切", "Crops only"), L.text("遮蔽與裁切", "Redactions and crops"), L.off])
        magnifier.addItems(withTitles: [L.off, "2×", "4×", "8×"])
        rows += [[NSTextField(labelWithString: L.text("編輯器複製", "Editor copy")), copyMode, NSView()],
                 [NSTextField(labelWithString: L.save), saveMode, NSView()],
                 [NSTextField(labelWithString: L.text("框選放大鏡", "Selection loupe")), magnifier, NSView()],
                 [NSTextField(labelWithString: L.text("預覽", "Preview")), preview, NSView()]]
        grid = NSGridView(views: rows)
        super.init()
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        for i in rows.indices where i < 2 || i >= rows.count - 4 { grid.row(at: i).mergeCells(in: NSRange(location: 1, length: 2)) }
        grid.row(at: 1).bottomPadding = 10
        grid.frame.size = grid.fittingSize
    }

    func set(_ settings: CaptureSettings) {
        delay.selectItem(at: CaptureSettings.delays.firstIndex(of: settings.delay) ?? 0)
        action.selectItem(at: CaptureAction.allCases.firstIndex(of: settings.action) ?? 0)
        for (i, shortcut) in settings.shortcuts.enumerated() {
            modifiers[i].selectItem(at: shortcut.modifier)
            keys[i].selectItem(at: shortcut.key + 1)
        }
    }

    var value: CaptureSettings {
        CaptureSettings(delay: CaptureSettings.delays[delay.indexOfSelectedItem],
                        action: CaptureAction.allCases[action.indexOfSelectedItem],
                        shortcuts: keys.indices.map {
                            CaptureShortcut(modifier: modifiers[$0].indexOfSelectedItem, key: keys[$0].indexOfSelectedItem - 1)
                        })
    }

    func setEditor(_ value: EditorPreferences) {
        copyMode.selectItem(at: value.copy.rawValue)
        saveMode.selectItem(at: value.save.rawValue)
        magnifier.selectItem(at: EditorPreferences.magnifications.firstIndex(of: value.magnification) ?? 2)
        preview.selectItem(at: value.preview.rawValue)
    }

    var editorValue: EditorPreferences {
        EditorPreferences(copy: EditorPreferences.Copy(rawValue: copyMode.indexOfSelectedItem) ?? .ask,
                          save: EditorPreferences.Save(rawValue: saveMode.indexOfSelectedItem) ?? .close,
                          preview: EditorPreferences.Preview(rawValue: preview.indexOfSelectedItem) ?? .cropOnly,
                          magnification: EditorPreferences.magnifications[magnifier.indexOfSelectedItem])
    }

    func run(_ settings: CaptureSettings, apply: (CaptureSettings) -> String?) {
        set(settings)
        setEditor(.load())
        let alert = NSAlert()
        alert.messageText = L.settings
        let hint = L.text("選定目標後才開始倒數。直接複製、釘選或儲存會略過遮蔽編輯。",
                          "The timer starts after selection. Copy, Pin and Save bypass redaction.")
        alert.informativeText = hint
        alert.accessoryView = grid
        alert.addButton(withTitle: L.text("套用", "Apply"))
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: L.text("還原預設值", "Reset Defaults"))
        while true {
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                guard value.valid else {
                    alert.informativeText = L.text("快捷鍵重複，請改用不同組合。", "Choose a different shortcut for each action.")
                    continue
                }
                guard let error = apply(value) else { editorValue.store(); return }
                alert.informativeText = error
            case .alertThirdButtonReturn:
                set(CaptureSettings())
                setEditor(EditorPreferences())
                alert.informativeText = hint
            default: return
            }
        }
    }
}
