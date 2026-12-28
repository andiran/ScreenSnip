# 開發版圖解 / Development build guide

[尚未發布的更新說明 / Unreleased changes](../releases/v2.3.0.md)

以下畫面均使用虛構的預約資料。All examples use fictional booking records.

## 繁體中文

### 框選與預覽

1. 按「截圖」擷取畫面。預設已選取實色遮蔽，直接拖曳框住敏感內容。放大鏡會顯示框選範圍的像素尺寸。
2. 放開滑鼠後可立即框選下一處。即使上一筆還在處理，實色遮蔽也會依序套用。按 Esc 取消正在拖曳的框選，按 ⌘Z 復原上一筆。
3. 等「複製」與「儲存」恢復可用，檢查每一處遮蔽後再按 ⌘C。若顯示「遮蔽中斷」，請先重新框選未遮蔽處。

視窗較窄時，單排工具列上的「截圖」、「複製」和「儲存」只顯示文字。右下角可以調整縮放。左側縮圖可切換文件。

<img src="editor-zh-TW.png" width="720" alt="已選取兩張縮圖，編輯器正在框選並顯示像素尺寸與放大鏡">

預設僅裁切會先預覽。即使關閉預覽，超出復原額度的手動遮蔽仍須確認。X、Y 從目前圖片左上角起算。可縮小範圍、勾選 1:1 查看實際像素，或取消此次操作。要逐次預覽，請在「⋯」的「截圖設定」選「遮蔽與裁切」。

<img src="preview-zh-TW.png" width="420" alt="實色遮蔽局部預覽與位置、尺寸和顏色控制">

### 多選與設定

按住 ⌘ 點選個別圖片或按住 Shift 選取範圍。右鍵選單的編號指出要複製或儲存的單張圖片，刪除則針對所選群組。確認刪除也會移除對應的截圖歷史。按 × 或 ⌘W 只關閉文件。請先儲存需要保留的文件。

<img src="menu-zh-TW.png" width="230" alt="複製或儲存第 2 張圖片，或刪除所選的 2 張圖片">

在「截圖設定」區分截圖後的快速動作與編輯器的複製偏好。前者可跳過遮蔽步驟，後者可選擇每次詢問、只複製或複製成功後刪除目前文件。

<img src="settings-zh-TW.png" width="420" alt="截圖後動作、編輯器複製、儲存、放大鏡與預覽偏好">

### 長截圖分頁

在「更多」的「錄製與文件」選擇「捲動長截圖」。避開固定標頭，每次保留至少一半重疊。完成後從第一頁開始，逐頁核對上下邊緣並完成遮蔽。右鍵點選任一分頁，選「儲存這組所有開啟的分頁」並指定資料夾。已關閉的分頁不會輸出，檔名保留原來的頁碼。

<img src="pages-zh-TW.png" width="720" alt="長圖分為四頁，側邊欄依序列出每頁尺寸">

## English

### Selection and preview

1. Click Capture and drag over sensitive details. Redact is selected by default. The loupe shows the selection size in pixels.
2. Release and start the next selection immediately. Solid masks apply in order, even while an earlier edit is processing. Esc cancels the current drag. Command-Z undoes the previous edit.
3. Wait for Copy and Save to become available. Check each mask before pressing Command-C. If you see “Redaction stopped”, reselect any uncovered areas first.

In narrow windows, Capture, Copy and Save show text only in the single toolbar. Zoom at the bottom right and switch documents using the thumbnails on the left.

<img src="editor-en.png" width="720" alt="Two selected thumbnails and a selection loupe showing pixel dimensions">

Crops show a preview by default. Manual redactions exceeding the undo budget require confirmation even with previews off. X and Y start at the top left of the current image. Reduce the area, select 1:1 to inspect pixels or cancel this edit. To preview each edit, choose Redactions and crops in Capture Settings under More (⋯).

<img src="preview-en.png" width="420" alt="Local redaction preview with coordinates, size and color controls">

### Multiple selection and settings

Command-click individual images or Shift-click a range. The menu identifies the single image to copy or save by number. Delete affects the entire selection. Confirmed deletion also removes matching capture history. The × button and Command-W only close the document. Save anything you want to keep first.

<img src="menu-en.png" width="230" alt="Copy or save image 2, or delete both selected images">

In Capture Settings, After Capture can bypass editing. Editor copy controls whether to ask, copy only or discard the current document after copying successfully.

<img src="settings-en.png" width="390" alt="Capture actions, copy and save preferences, loupe and previews">

### Long captures

Choose More → Recording &amp; Documents → Scrolling Capture. Exclude fixed headers and keep at least half of each frame in view as you scroll. Review boundaries and redact each page. Right-click a page, choose Save All Open Pages in Group and select a folder. Closed pages are skipped and original page numbers are preserved.

<img src="pages-en.png" width="720" alt="Four pages of a long capture with dimensions for each thumbnail">
