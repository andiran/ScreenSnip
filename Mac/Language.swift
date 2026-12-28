import Foundation

enum InterfaceLanguage: String, CaseIterable {
    case taiwan = "zh-Hant-TW"
    case english = "en"

    // A saved choice wins. Otherwise follow the system: Chinese gets zh-Hant-TW, everything else English.
    static func current(in defaults: UserDefaults = .standard,
                        preferred: [String] = Locale.preferredLanguages) -> Self {
        if let saved = Self(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") { return saved }
        return preferred.first?.hasPrefix("zh") == true ? .taiwan : .english
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "interfaceLanguage")
    }

    var name: String { self == .english ? "English" : "繁體中文（台灣）" }
}

enum L {
    static func text(_ taiwan: String, _ english: String) -> String {
        InterfaceLanguage.current() == .english ? english : taiwan
    }

    static var empty: String { text("擷取畫面，或將圖片拖放到這裡", "Capture your screen or drop an image here") }
    static var formats: String { text("支援 PNG、JPEG、HEIC 和 TIFF", "PNG, JPEG, HEIC and TIFF") }
    static var openImage: String { text("開啟圖片…", "Open Image…") }
    static var loading: String { text("正在載入圖片…", "Loading image…") }
    static var replace: String { text("開啟新圖片", "Open New Image") }
    static var invalidImage: String { text("無法讀取圖片。請選擇一張 PNG、JPEG、HEIC 或 TIFF 圖片。", "Choose a single readable PNG, JPEG, HEIC or TIFF image.") }
    static var imageLimit: String { text("圖片過大，最多 4,800 萬像素，每邊最多 32,768 像素。", "Image too large. Limit: 48 MP and 32,768 pixels per side.") }
    static var redo: String { text("重做", "Redo") }
    static var redone: String { text("已重做上一步。", "Last edit redone.") }
    static var redoError: String { text("無法重做上一步。", "Couldn’t redo the last edit.") }
    static var screen: String { text("擷取全螢幕", "Capture Screen") }
    static var fit: String { text("符合視窗", "Fit") }
    static var width: String { text("滿寬", "Fit Width") }
    static var shortcut: String { text("⌘N 擷取區域", "⌘N Capture Area") }
    static var mosaic: String { text("馬賽克", "Mosaic") }
    static var blur: String { text("模糊", "Blur") }
    static var solid: String { text("實色遮蔽", "Redact") }
    static var crop: String { text("裁切", "Crop") }
    static var area: String { text("擷取區域", "Capture Area") }
    static var undo: String { text("復原", "Undo") }
    static var copy: String { text("複製", "Copy") }
    static var save: String { text("儲存 PNG", "Save PNG") }
    static var hint: String { text("從選單列或使用快捷鍵擷取畫面", "Capture from the menu bar or use a keyboard shortcut.") }
    static var saveQuestion: String { text("要先儲存目前的圖片嗎？", "Save this image first?") }
    static var discardWarning: String { text("這張圖片尚未複製或儲存。選擇捨棄會失去圖片和復原紀錄。", "You haven’t copied or saved this image. Discarding it removes the image and undo history.") }
    static var saveAs: String { text("儲存 PNG…", "Save PNG…") }
    static var cancel: String { text("取消", "Cancel") }
    static var discard: String { text("捨棄並", "Discard and ") }
    static var quit: String { text("結束", "Quit") }
    static var close: String { text("關閉", "Close") }
    static var title: String { text("截圖遮蔽 2.3.0", "ScreenSnip 2.3.0") }
    static var tools: String { text("編輯工具", "Editing tools") }
    static var widthHint: String { text("將圖片放大到視窗寬度，可上下捲動", "Fit the image to the window width and scroll vertically") }
    static var smaller: String { text("縮小", "Zoom Out") }
    static var larger: String { text("放大", "Zoom In") }
    static var editor: String { text("截圖編輯區", "Screenshot editor") }
    static var quitApp: String { text("結束截圖遮蔽", "Quit ScreenSnip") }
    static var file: String { text("檔案", "File") }
    static var closeWindow: String { text("關閉視窗", "Close Window") }
    static var edit: String { text("編輯", "Edit") }
    static var copyImage: String { text("複製圖片", "Copy Image") }
    static var cut: String { text("剪下", "Cut") }
    static var paste: String { text("貼上", "Paste") }
    static var selectAll: String { text("全選", "Select All") }
    static var view: String { text("顯示", "View") }
    static var appName: String { text("截圖遮蔽", "ScreenSnip") }
    static var openEditor: String { text("顯示編輯器", "Show Editor") }
    static var clear: String { text("關閉視窗時清除圖片", "Clear Image on Close") }
    static var cropHint: String { text("框選要保留的範圍，放開即可裁切。", "Drag to select the area to keep. Release to crop.") }
    static var redactHint: String { text("拖曳框選要遮蔽的區域。", "Drag to select an area to cover.") }
    static var newCapture: String { text("擷取新截圖", "Capture Again") }
    static var cancelled: String { text("已取消截圖。", "Capture cancelled.") }
    static var tooLarge: String { text(" 此步驟超過復原容量，無法復原。", " This edit exceeds the undo limit and can’t be undone.") }
    static var cropped: String { text("已裁切為 %d × %d 像素，已切回實色遮蔽。", "Cropped to %d × %d pixels. Switched to Redact.") }
    static var cropError: String { text("裁切失敗，請重新框選。", "Couldn’t crop the image. Select the area again.") }
    static var mosaicDone: String { text("已套用馬賽克。可繼續框選其他區域。", "Mosaic applied. Drag to select another area.") }
    static var blurDone: String { text("已套用模糊。可繼續框選其他區域。", "Blur applied. Drag to select another area.") }
    static var solidDone: String { text("已套用實色遮蔽。可繼續框選其他區域。", "Opaque mask applied. Drag to select another area.") }
    static var editError: String { text("無法處理這個區域，請重新框選。", "Couldn’t edit this area. Select it again.") }
    static var maskInterrupted: String {
        text("遮蔽中斷，請檢查圖片並重新框選未遮蔽處。", "Redaction stopped. Check the image and reselect any uncovered areas.")
    }
    static var undone: String { text("已復原上一步。", "Last edit undone.") }
    static var undoError: String { text("無法復原上一步。", "Couldn’t undo the last edit.") }
    static var copied: String { text("已複製圖片，僅限在這台 Mac 貼上。", "Copied for pasting on this Mac only.") }
    static var copyError: String { text("無法複製圖片。", "Couldn’t copy the image.") }
    static var filename: String { text("截圖.png", "Screenshot.png") }
    static var saved: String { text("已儲存 PNG。", "PNG saved.") }
    static var saveError: String { text("無法儲存圖片。請檢查目的地後再試一次。", "Couldn’t save the image. Check the destination and try again.") }
    static var permission: String { text("請在「隱私權與安全性」允許螢幕錄製，再重新開啟截圖遮蔽。", "Allow screen recording in Privacy & Security, then reopen ScreenSnip.") }
    static var noDisplay: String { text("找不到可擷取的螢幕。", "No display available for capture.") }
    static var captureError: String { text("擷取失敗。請檢查螢幕錄製權限後重試。", "Capture failed. Check screen recording access and try again.") }
}

extension L {
    static var settings: String { text("截圖設定", "Capture Settings") }
    static var delay: String { text("延遲截圖", "Capture Delay") }
    static var afterCapture: String { text("截圖後", "After Capture") }
    static var off: String { text("關閉", "Off") }
    static var pin: String { text("釘選圖片", "Pin Image") }
    static var closePins: String { text("關閉所有釘選", "Close All Pins") }
    static var unlockPins: String { text("恢復釘選互動", "Enable Pin Interaction") }
    static var unavailable: String { text("無法使用", "Unavailable") }
    static var lastAreaError: String {
        text("上次的螢幕範圍已失效，請重新框選。", "The previous display area is unavailable. Select a new area.")
    }
    static func delayTitle(_ seconds: Int) -> String {
        seconds == 0 ? text("立即", "Immediately") : text("\(seconds) 秒", "\(seconds) seconds")
    }
}
