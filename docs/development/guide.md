# 圖解操作與開發紀錄 / Illustrated guide and development notes

[v2.3.1 版本說明 / Release notes](../releases/v2.3.1.md)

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

從工具列「截圖」旁的下拉選單、選單列或「檔案」選擇「捲動長截圖」。此功能不套用延遲秒數。v2.3.1 的入口仍在「更多」的「錄製與文件」。避開固定標頭，每次保留至少一半重疊。完成後從第一頁開始，逐頁核對上下邊緣並完成遮蔽。右鍵點選任一分頁，選「儲存這組所有開啟的分頁」並指定資料夾。已關閉的分頁不會輸出，檔名保留原來的頁碼。

<img src="capture-menu-zh-TW.png" width="154" alt="截圖選單依序列出全螢幕、視窗、上次範圍、延遲截圖與捲動長截圖">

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

Choose Scrolling Capture from the menu beside Capture in the toolbar, the menu bar or File. Capture Delay does not apply. In v2.3.1 it is still under More → Recording &amp; Documents. Exclude fixed headers and keep at least half of each frame in view as you scroll. Review boundaries and redact each page. Right-click a page, choose Save All Open Pages in Group and select a folder. Closed pages are skipped and original page numbers are preserved.

<img src="capture-menu-en.png" width="236" alt="Capture menu with screen, window, last area, delay and scrolling capture">

<img src="pages-en.png" width="720" alt="Four pages of a long capture with dimensions for each thumbnail">

## v2.3.1 辨識基準 / Recognition benchmark

執行 `zsh Tests/run.sh --vision --benchmark`。以下是同一台 Apple Silicon Mac、Swift 6.2.1、最佳化編譯的本機紀錄。每項先暖機一次，再取七次中位數，單位為毫秒。原版使用 b3a9f16 加入相同的未快取量測。最後一輪同時執行完整測試。Vision 耗時會隨環境波動。

Run `zsh Tests/run.sh --vision --benchmark` on the same Mac. These local medians use one warm-up and seven timed iterations with Swift 6.2.1 and `-O` on Apple Silicon. The baseline adds the uncached measurements to b3a9f16. The final run used the full suite. Vision timings vary across runs.

| 測項 / Workload (ms) | 原版 / Baseline | 規則優化 / Stage 1 | 完成版 / Final | 重掃 / Cache hit |
| --- | ---: | ---: | ---: | ---: |
| 1,200 行 / lines | 11.95 | 5.10 | 5.05 | — |
| OCR | 80.73 | 72.00 | 67.90 | <0.01 |
| 智慧遮蔽 / Smart Redact | 89.96 | 78.96 | 73.56 | 0.22 |

980 × 230 合成圖逐字核對兩行文字、Email 與 IPv4 的分類及上下位置。重掃另比對所有候選框。計時不含視窗顯示與使用者操作。這組樣本無法估計一般圖片的準確率或人臉召回率。

The 980 × 230 fixture checks exact text, email and IPv4 categories and vertical placement. Cache hits also check every rectangle against the fresh result. Timings exclude UI presentation and interaction. This fixture cannot estimate general OCR accuracy or face recall.

### 第三輪大型圖片基準 / Round 3 large-image benchmark

在同一台 Mac、同一系統版本分開啟動測試程序。測試只使用記憶體內的合成文字。前一節的「完成版」指第一輪小圖紀錄。下列時間不含產生測試圖片、建立視窗及使用者操作。

Launch separate processes on the same Mac and OS version. All fixtures are synthetic and generated in memory. “Final” in the preceding small-image table refers to round 1. Large-image timings exclude fixture creation, window presentation and user interaction.

```sh
zsh Tests/run.sh --large-vision
zsh Tests/run.sh --large-vision --smart
zsh Tests/run.sh --large-vision --warm --switch-mode
zsh Tests/run.sh --large-vision --warm --switch-mode --smart
zsh Tests/run.sh --large-vision --prepare
```

每列 LARGE 依序列出智慧遮蔽開關、寬高、行數、完全符合的 Email 和 IPv4 次數、候選數、文字與依序排列的分類及座標摘要、三次運算毫秒。對照相同模式與圖片的 LARGE 和 SWITCH 摘要。PREP 強制允許測試排程，不依賴電池狀態。它會測試取消、共用工作及與完整辨識比對。

Each LARGE row reports smart mode, width, height, rows, exact email and IPv4 counts, candidate count, a digest of text and ordered categories and rectangles, and three durations in ms. Compare LARGE and SWITCH digests for the same mode and fixture. PREP injects permission to schedule regardless of battery status and checks cancellation, shared work and output against a full scan.

| 4000 × 12000, 24 行 / rows | 第二輪首次 / Round 2 first (ms) | 第三輪暖機後首次 / Round 3 after warm-up (ms) | Email / IPv4 |
| --- | ---: | ---: | ---: |
| OCR | 4840 | 576 | 23 / 21 |
| 智慧遮蔽 / Smart Redact | 970 | 777 | 23 / 21 |

這是各一次新程序的觀察值。兩次第三輪測試另花 4417、264 毫秒暖機。系統快取狀態會影響首次延遲，勿將兩欄差距視為固定收益。48 MP、200 行小字圖兩版都沒有辨識到文字，不能列為成功辨識。

These are individual fresh-process observations. Warm-up separately took 4417 and 264 ms. System cache state affects first-use latency, so the differences are not guaranteed savings. Both versions returned no text on the 48 MP, 200-row small-print fixture. Treat it as a miss.

#### 最終測試 / Final verification

上表為第三輪試跑。最終測試的 48 MP 大字圖在暖機後首次 OCR 為 588 ms，智慧遮蔽為 763 ms，另計暖機 4703、246 ms。未暖機的另一輪分別為 753、947 ms。獨立的 PREP 測試含 450 ms 延遲，排程後 1220 ms 就緒。此時取得文字花 14 µs，補做人臉偵測並取得遮蔽候選花 189 ms。這些數字不代表視窗已顯示。五組圖片在兩種模式下直接辨識與切換模式的摘要均與第二輪相同。

The preceding table is a trial run. On the final 48 MP large-print fixture, the first OCR and Smart Redact calls took 588 and 763 ms after separate warm-ups of 4703 and 246 ms. Separate runs without warm-up took 753 and 947 ms. In the independent PREP test, results were ready 1220 ms after scheduling, including the 450 ms delay. Reading text then took 14 µs. Adding face detection to return redaction candidates took 189 ms. These measurements exclude presentation. Both direct and cross-mode digests matched round 2 across all five fixtures in both modes.

同負載直接掃描測試使用 `/usr/bin/time -l`，排除編譯器，單位為 MiB。RSS 和程序記憶體峰值分開記錄，不能視作快取大小。未量測電池能耗。

Matched direct-scan runs measured with `/usr/bin/time -l` exclude compilation. RSS and footprint are separate process metrics in MiB, not cache sizes. Battery energy was not measured.

| 測試 / Test | 第二輪 footprint | 第三輪 footprint | 第二輪 RSS | 第三輪 RSS |
| --- | ---: | ---: | ---: | ---: |
| OCR | 827 | 819 | 2241 | 2234 |
| 智慧遮蔽 / Smart Redact | 842 | 833 | 3828 | 4029 |

### 第四輪：密集小字與快取 / Round 4 — Dense text and caching

背景 OCR 被快捷鍵接手後，快取要保留文字框。以 `zsh Tests/run.sh --vision` 驗證 OCR 結果重新寫入快取後再執行智慧遮蔽。大型測試使用上方指令，另可加 `--switch-mode` 比較兩種模式。第四輪的 PREP 計時先準備整圖 OCR，再計入使用者要求的補掃，最後以完整文字快取轉到智慧遮蔽。單張圖片預設等待 180 ms，快速切換時等待 700 ms。15 秒內不重複啟動背景分析。

The OCR cache must retain text rectangles when a foreground command takes over background work. Run `zsh Tests/run.sh --vision` for the cache regression. Use the large-image commands above with `--switch-mode` to compare modes. PREP now times whole-image preparation, foreground OCR including any extra regions, then Smart Redact using the completed OCR cache. The initial delay is 180 ms for a single image and 700 ms during rapid switching. Background starts are spaced at least 15 seconds apart.

合成圖每張有 200 行。下表以分類相符且單一候選框完整包住測試字串的排版範圍計數，每行每類最多一次。精確字串次數可含重複。時間為三次未命中快取的中位數，單位為毫秒，未計顯示時間。

Each synthetic image contains 200 rows. Coverage requires one box of the right category enclosing the target typographic bounds, counted once per row and category. Exact string occurrences can include duplicates. Durations are medians of three uncached runs in milliseconds and exclude presentation.

| 圖片 / Image | Email 框 / boxes | IPv4 框 / boxes | Email / IPv4 精確字串 / exact strings | OCR ms | 智慧遮蔽 / Smart ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 24 MP 整圖 / whole | 3 | 26 | 1 / 30 | 775 | 839 |
| 24 MP 補掃 / supplemented | 200 | 200 | 150 / 202 | 5773 | 5923 |
| 48 MP 整圖 / whole | 0 | 0 | 0 / 0 | 93 | 245 |
| 48 MP 補掃 / supplemented | 200 | 200 | 149 / 200 | 5277 | 5543 |

補掃保留原有文字及候選。灰階縮圖只判斷版面，原始像素依序分段辨識，每段上限 4 MP，每張最多 16 段。此法只處理符合條件的高密度長圖，可能有重複、漏辨或多欄順序問題。非密集圖的六組摘要與基準一致。48 MP 大字圖單次排程至就緒為 1179 ms，取文字 27 µs，追加人臉偵測為 188 ms。初始化時間波動，排程提早不保證每次都更快。

The additional pass retains original observations. A grayscale thumbnail guides layout detection only. Recognition uses original pixels sequentially, up to 4 MP per region and 16 regions per image. Only qualifying tall, dense layouts trigger it. Duplicates, missed text and reading-order issues remain possible. All six sparse-image digests matched the baseline. For one 48 MP large-print run, preparation took 1179 ms, retrieving text took 27 µs and adding face detection took 188 ms. Initialization varies, so earlier scheduling cannot guarantee faster results on every run.

### 第五輪基準：多欄、跨段與字型 / Round 5 baseline — Columns, boundaries and typefaces

本節表格是修正前的基準，辨識程式與第四輪相同。修正結果見下一節。每張合成圖高 12,000 px，每欄約 200 行，所有 Email 與 IPv4 都不重複。

The table in this section is the baseline before any fix, using the round 4 recognition code. The next section covers the fixes. Each synthetic image is 12,000 px tall with about 200 rows per column. Every email and IPv4 value is unique.

```sh
zsh Tests/run.sh --layout-vision
zsh Tests/run.sh --layout-vision --columns
zsh Tests/run.sh --layout-vision --wide
zsh Tests/run.sh --layout-vision --seams
zsh Tests/run.sh --layout-vision --fonts --details
```

加上 `--smart` 可改測智慧遮蔽，`--repeat` 取三次耗時並核對結果一致，`--details` 列出仍有字形露出的項目。WHOLE 是整圖辨識，FULL 含補掃。`ink` 表示單一候選框包住全部字形，`covered` 另要求分類相符並包住含下伸空間的排版範圍，`exact` 是逐字正確的項目數，`repeated` 是多出的相同字串，`extra-boxes` 是同一項目多出的候選框。程式強制檢查補掃不會遺失整圖結果、邊界上的項目都有完整候選框，以及每段至少有一個候選。其他辨識品質僅列印，不設及格線。

Add `--smart` for Smart Redact, `--repeat` for three timed runs with a consistency check, or `--details` to list values with exposed glyphs. WHOLE is the whole-image pass and FULL includes the additional regions. `ink` means one box hides every glyph. `covered` also requires the right category and the typographic bounds, including descender space. `exact` counts correctly read values, `repeated` counts surplus copies and `extra-boxes` counts surplus boxes on the same value. The test enforces retention of whole-image results, a complete box for every value on a boundary and at least one candidate per region. Other recognition quality is reported without a pass mark.

| 圖片 / Image | Email ink | IPv4 ink | Email / IPv4 exact | 多餘框 / Extra boxes | OCR ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 兩欄 / 2 columns | 400/400 | 400/400 | 377 / 400 | 1 | 8936 |
| 兩欄錯行 / 2 offset columns | 400/400 | 400/400 | 376 / 400 | 1 | 9001 |
| 三欄 / 3 columns | 600/600 | 600/600 | 513 / 600 | 16 | 10840 |
| 四欄，寬 4,000 px / 4 wide columns | 0/800 | 0/800 | 0 / 0 | 0 | 115 |
| 跨段 A / Boundary A | 194/194 | 194/194 | 167 / 194 | 245 | 8415 |
| 跨段 B / Boundary B | 193/194 | 193/194 | 164 / 193 | 246 | 8678 |
| 跨段大字 / Tall boundary text | 170/170 | 169/169 | 163 / 169 | 73 | 6994 |
| Helvetica | 200/200 | 200/200 | 169 / 200 | 235 | 9810 |
| Menlo | 117/200 | 173/200 | 65 / 173 | 1 | 7277 |
| Courier New | 136/200 | 200/200 | 99 / 200 | 5 | 6870 |
| Times New Roman | 198/200 | 200/200 | 167 / 200 | 199 | 9266 |
| PingFang TC | 199/200 | 200/200 | 199 / 200 | 79 | 7193 |
| Songti TC | 189/200 | 200/200 | 184 / 200 | 129 | 8786 |
| Helvetica Neue Light | 200/200 | 200/200 | 199 / 200 | 130 | 8681 |
| Avenir Next UltraLight | 200/200 | 199/200 | 164 / 199 | 295 | 9237 |

耗時為單次循序執行，未計顯示時間，不能與前幾輪的三次中位數直接比較。另一次分組同時執行的文字與候選摘要完全相同。

Durations are single samples from one sequential run and exclude presentation. Do not compare them directly with the three-run medians above. A separate run with the groups in parallel produced identical digests.

- 文字區寬於 2,560 px 時不補掃，四欄圖完全沒有結果。
- 跨段 B 有一行的文字正確，Email 與 IPv4 框卻遺失。框的中心落在下一段，因此被上一段捨棄，下一段也沒有補回。
- Menlo 有一整段（第 77 至 102 行）沒有任何候選，其餘多為 `example` 中間被插入空格。Courier New 多為 `@` 被讀成 `C`，因此不符合 Email 規則。
- 多欄文字依列交錯輸出，不會先讀完一欄。

- Text wider than 2,560 px gets no additional pass, so the four-column image returns nothing.
- One row in Boundary B is read correctly but loses its email and IPv4 boxes. Their centres fall in the next region, so the upper region drops them and the lower one does not restore them.
- One entire Menlo region (rows 77 to 102) has no candidates. Most other misses insert a space inside `example`. Courier New often reads `@` as `C`, which fails the email rule.
- Multi-column text is interleaved row by row rather than read one column at a time.

### 第五輪修正：分段漏框 / Round 5 fix — Boxes lost between regions

- **邊界丟框：** 相鄰兩段對同一行的中心判斷略有不同，可能互相認為該由對方處理。現在兩側各多收一些範圍，候選框 40 px、文字 12 px，再去除位置與內容重複的文字。
- **整段沒有候選：** Vision 把 Menlo 的該段判為上下顛倒，讀出無法比對的文字。現在依文字框方向偵測，必要時稍微移動裁切範圍重試，每段最多 3 次，每張圖最多 8 次。各次的候選框都保留。

- **Boxes lost at boundaries:** Neighbouring regions measured the same line slightly differently, so each could leave it to the other. Both now accept a margin, 40 px for boxes and 12 px for text, and text repeated at the same position is dropped.
- **Region without candidates:** Vision took that Menlo region for an upside-down page and returned unusable text. The orientation of the text boxes now reveals this, and the region is retried with a slightly shifted crop, up to 3 times per region and 8 per image. Boxes from every attempt are kept.

| 圖片 / Image | Email ink | IPv4 ink | 多餘框 / Extra boxes | OCR ms |
| --- | ---: | ---: | ---: | ---: |
| 跨段 B / Boundary B | 193 → 194/194 | 193 → 194/194 | 246 → 255 | 8580 → 8578 |
| Menlo | 117 → 129/200 | 173 → 199/200 | 1 → 8 | 7277 → 7955 |
| Courier New | 136 → 139/200 | 200 → 200/200 | 5 → 12 | 6870 → 6718 |
| PingFang TC | 199 → 200/200 | 200 → 200/200 | 79 → 92 | 7193 → 7210 |

其餘版面的完整遮蔽數不變。代價是邊界附近候選較多，三欄圖由 16 個多餘框增至 64 個。智慧遮蔽與文字辨識的計數相同。真正上下顛倒的 Helvetica 長圖結果不變，但重試使單次耗時由 8.7 增至 14.0 秒。耗時皆為單次量測。寬版面、等寬字型誤讀，以及不補掃的圖片整張被誤判方向，都不在這次修正範圍。

Complete coverage is unchanged for the other layouts. The cost is more boxes near boundaries: the three-column image went from 16 to 64 extra boxes. Smart Redact and OCR gave the same counts. A Helvetica page that really is upside down gives the same result, but retries raised its time from 8.7 to 14.0 seconds. All durations are single samples. Wide layouts, misread monospaced text and wrong orientation on images without an additional pass are outside this fix.

### 第五輪：寬版長圖 / Round 5 — Wide pages

文字區寬於 2,560 px 的密集長圖現在會左右拆開補掃。優先切在至少 64 px 的欄間空白，找不到就讓相鄰部分重疊 640 px。每段仍不超過 4 MP，以原始像素循序處理，寬版每張最多 28 段，足以涵蓋 48 MP 以內的尺寸。2,560 px 以內的版面維持原本的分段方式與 16 段上限。比對規則沒有變更。

Dense tall pages whose text is wider than 2,560 px are now split horizontally for the additional pass. Splits prefer a blank gutter of at least 64 px. Otherwise neighbouring parts share 640 px. Regions are still at most 4 MP, use original pixels and run one at a time. Wide pages allow up to 28 regions, enough for any size within 48 MP. Layouts within 2,560 px keep the same regions and the limit of 16. Matching rules are unchanged.

測試也發現，同一段裡可能只有幾行被判為上下顛倒。上一節的整段重試因此改為逐行判斷，先只重讀這些行的周圍，整段顛倒時才移動裁切範圍。每段最多 3 次，每張圖的上限為 8 次或段數的一半，取較大者。

Testing also showed that only a few lines of a region can be taken for upside-down text. The retry in the previous section now works per line and first rereads just the area around them. It shifts the crop only when the whole region is affected. The limit is 3 per region, and per image either 8 or half the number of regions, whichever is larger.

| 4000 × 12000 | Email ink | IPv4 ink | Email / IPv4 exact | 多餘框 / Extra boxes | OCR ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 四欄 / 4 columns | 0 → 800/800 | 0 → 800/800 | 709 / 800 | 98 | 19156 |
| 四欄錯行 / 4 offset columns | 800/800 | 800/800 | 701 / 800 | 122 | 19864 |
| 六欄無空白 / 6 columns, no gutter | 1200/1200 | 1200/1200 | 1054 / 1200 | 380 | 25844 |

智慧遮蔽的計數相同。其餘 14 種版面的完整遮蔽數不變，第四輪大圖摘要完全一致。耗時為單次循序量測，未計顯示時間。高度不足 4,096 px 的寬圖仍不補掃。

Smart Redact gave the same counts. Complete coverage is unchanged for the other 14 layouts, and the round 4 large-image digests are identical. Durations are single sequential samples and exclude presentation. Wide images shorter than 4,096 px still get no additional pass.

### 第五輪：進度與取消 / Round 5 — Progress and cancellation

補掃時狀態列顯示「正在補掃 3/16… 按 Esc 取消」。取消會中止執行中的 Vision 要求，不必等該段完成，也適用於快捷鍵接手的背景辨識。取消後不顯示結果、不寫入快取，圖片與復原紀錄不變，下次辨識會重新開始。套用遮蔽的步驟不能以 Esc 取消。

The status bar shows “Scanning region 3 of 16… Esc cancels” during the additional pass. Cancelling stops the running Vision request without waiting for its region, including background work taken over by a shortcut. No result is shown or cached, the image and undo history stay unchanged, and the next command starts again. Esc does not interrupt applying redactions.

`zsh Tests/run.sh --appkit --vision` 分別在接手背景辨識、整圖辨識及第 2 段補掃時送出 Esc，並檢查最小視窗能完整顯示中英文提示。本機單次等待分別為 99、926、94 ms。17 種版面與第四輪智慧遮蔽大圖的摘要，與加入此功能前完全相同。

`zsh Tests/run.sh --appkit --vision` sends Escape while taking over background work, during the whole-image pass and in the second region. It also checks that both languages fit the minimum window. Single local runs stopped after 99, 926 and 94 ms. Digests of all 17 layouts and the round 4 Smart Redact large images are identical to those before this change.
