# Changelog · 版本紀錄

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
