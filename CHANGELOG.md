# Changelog · 版本紀錄

## 2.3.2

捲動長截圖移到截圖選單，與其他截圖方式放在一起。

- Move Scrolling Capture from Recording & Documents to the capture menus in the toolbar, menu bar and File. How it captures, joins and splits pages is unchanged.

## 2.3.1

新增縮圖側邊欄、長截圖分頁與連續遮蔽。加強密集小字長圖的辨識，並支援擷取其他 App 打開的選單。包含未正式發布的 2.2.0 至 2.3.0 的變更。

- Manage open images in a thumbnail sidebar with multiple selection. Each image keeps its own tool, zoom, scroll position and undo history.
- Split long scrolling captures and vertical joins into pages, and save all open pages in a group.
- Drag solid masks one after another without waiting. Crops show a full-resolution preview by default.
- Read more text in tall images filled with small print, with progress and Esc to cancel. Recognize Text and Smart Redact share results.
- Keep open menus from other apps in area captures by freezing the screen before selection.
- Includes changes from the 2.2.0 to 2.3.0 development versions, which had no release.

## 2.1.5

確認複製時按 Enter 只複製並繼續編輯，按 Esc 取消。改善中英文工具列間距。

- Press Return to copy and keep editing, or Escape to cancel. Keep toolbar icons and labels separated when switching languages.

## 2.1.4

新增「只複製」，保留目前圖片和編輯紀錄。

- Choose Copy Only to keep editing the current image after copying.

## 2.1.3

複製並刪除前先詢問，取消時保留剪貼簿和圖片。

- Ask before copying and discarding an image. Cancel keeps the clipboard and editor unchanged.

## 2.1.2

所有圖片來源都支援複製成功後隱藏編輯器，只移除目前文件。

- Hide the editor after copying any image successfully. Discard only the copied document and keep other edits in memory.

## 2.1.1

複製截圖成功後清除該截圖和對應歷史，沒有其他文件時關閉編輯器。

- Discard the current capture and its matching history entry after a successful copy. Close the editor if no other document remains.

## 2.1

實色遮蔽支援預設色、自訂顏色與圖片取色。

- Choose one of seven solid colors, a custom color or a pixel from the current image.
- Use the saved RGB color for manual and smart redaction. Ignore alpha and replay the original color on redo.

## 2.0

新增多文件編輯、圖片拼接、手動捲動擷取，以及無聲 GIF 和 MP4 錄製。

- Keep multiple documents and combine flattened images in opening order.
- Add manual scrolling with automatic overlap detection, GIF and silent H.264 MP4 recording.
- Add release packaging and an optional external updater for Developer ID builds.

## 1.5

新增美化預覽、分享、多格式匯出及選用的截圖歷史。

- Preview size, padding, rounded corners, shadow and gradient backgrounds before saving, copying or sharing.
- Export PNG, JPEG or TIFF and open the native macOS share picker.
- Add optional session-only capture history with count and memory limits.

## 1.4

新增本機文字辨識、人臉與敏感資訊偵測及批次遮蔽。

- Recognize text locally with Vision and copy selected text or the full result.
- Review face and sensitive text candidates before applying a batch of solid masks.
- Test matching, coordinate conversion, batch undo and redo, and optional Vision recognition.

## 1.3

新增視窗截圖、重複擷取、倒數計時、快捷鍵設定及圖片置頂。

- Capture a selected window or repeat the last selected area. Choose a cancellable 3, 5 or 10 second delay.
- Configure global shortcuts and choose Edit, Copy, Pin or Save PNG after capture.
- Pin multiple flattened images with zoom, opacity, click-through, copy and close controls.
- Add preference, region validation, pin, timer and synthetic window tests.

## 1.2

新增七種標註工具，支援編輯、復原與合併匯出。

- Add arrows, rectangles, ellipses, single-line text, numbered badges, pen and translucent highlighter.
- Select, move, recolor, restyle or delete marks. Double-click a text label to revise it.
- Share undo and redo across drawings, crops and redaction. Copy and Save render a flattened PNG.
- Add bilingual tool hints, single-key shortcuts and tests for mark placement, clipping, redaction order and export.

## 1.1

支援匯入、貼上、拖放、重做及雙語空白編輯器。

- Open, paste or drop one local image. Import supports PNG, JPEG, HEIC/HEIF and TIFF with orientation correction and size checks.
- Redo edits and crops with Command + Shift + Z. A new edit clears the redo branch.
- Add a bilingual empty editor with Open and Paste actions.
- Separate the canvas, scaling, editor tools, hotkeys and image inputs. Compile the production layout code directly in tests.
- Add import, history, selection, AppKit and performance checks.

## 1.0

Initial release.

- Native macOS menu bar app for Apple silicon and Intel Macs running macOS 13 or later.
- Reopen the editor from the Dock or menu bar.
- Switch between Traditional Chinese (Taiwan) and English from the toolbar or menus. The app remembers your choice.
- Region and full-display capture with global shortcuts.
- Opaque solid redaction, mosaic, blur, cropping, zoom and flattened PNG export.
- Clear images on window close by default, with a persistent menu setting.
- Save, cancel or discard before losing an unexported capture.
- A successful Save PNG closes the editor and clears the image.
- While a save panel is open, undo and copy shortcuts leave the image untouched.
- The first launch follows the system language.
- Up to 30 undo steps with an estimated 128 MiB history budget.
- Synthetic image tests, bilingual documentation and MIT licensing.

第一版。

- 支援 macOS 13 以上、Apple Silicon 與 Intel Mac，啟動後常駐選單列。
- 點一下 Dock 圖示即可重新開啟編輯器。
- 可從工具列或選單切換繁體中文（台灣）與英文，並記住語言偏好。
- 提供區域與全螢幕截圖、全域快捷鍵、實色遮蔽、馬賽克、模糊、裁切、縮放及 PNG 匯出。
- 預設關閉時清除圖片，可記住選單設定。未匯出前提供儲存、取消或捨棄提示。
- 儲存 PNG 成功後會關閉編輯器並清除圖片。
- 存檔面板開啟時，復原與複製快捷鍵不會影響圖片。
- 首次啟動依系統語言顯示介面。
- 復原最多 30 步，歷史像素資料估算上限為 128 MiB。
- 包含合成圖片測試、雙語說明及 MIT 授權。

Dock behavior was verified on a Mac. Automated tests cover redaction, export, zoom, undo and language preferences.

Dock 操作已在 Mac 實機驗證。自動測試涵蓋遮蔽、匯出、縮放、復原與語言偏好設定。
