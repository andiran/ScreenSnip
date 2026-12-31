# ScreenSnip · 截圖遮蔽

Capture, redact and share on macOS.

[繁體中文](README.zh-TW.md) · [Privacy](#privacy) · [Security](SECURITY.md) · [Changes](CHANGELOG.md)

A native macOS menu bar app for capturing an area, window, display or scrolling page, covering sensitive details and sharing a flattened PNG. Smart Redact and text recognition run locally. The app runs on Apple silicon and Intel Macs with macOS 13 or later. The interface supports Traditional Chinese (Taiwan) and English. On first launch it follows your system language: Chinese systems get Traditional Chinese, all others get English.

<img src="docs/screenshot-en.png" width="720" alt="ScreenSnip 2.3.2 editor with three thumbnails in the sidebar and the email, phone and reference of a made-up booking covered in black">

The screenshot uses made-up data.

**[Download v2.3.2 source ZIP](https://github.com/andiran/ScreenSnip/archive/refs/tags/v2.3.2.zip)** · [Release notes](docs/releases/v2.3.2.md) · [MIT license](LICENSE)

> [!IMPORTANT]
> This is a source-only release. Build it on your Mac. The build script creates a separate ZIP containing a locally signed app with an ad hoc signature, without Developer ID signing or Apple notarization.

## Get started

Run on macOS 13 or later on Apple silicon or Intel. Build with Xcode Command Line Tools including a macOS 14 or newer SDK. Full Xcode is optional. The verified toolchain uses Swift 6.2.1 and the macOS 26.1 SDK. If the tools are missing, run the command below in Terminal and wait for installation to finish.

```sh
xcode-select --install
```

ScreenSnip is built for both Apple silicon and Intel Macs, but this version has not been run on an Intel Mac or macOS 13.

### Get the source

Choose either method.

**Download the source ZIP from GitHub**

1. Download the [v2.3.2 source ZIP](https://github.com/andiran/ScreenSnip/archive/refs/tags/v2.3.2.zip).
2. Open Downloads in Finder and double-click the ZIP to extract it.
3. The default folder name is **ScreenSnip-2.3.2**. In Terminal, enter that folder.

```sh
cd ~/Downloads/ScreenSnip-2.3.2
```

If the folder name or location differs, type `cd ` with a trailing space, drag the extracted folder into Terminal and press Return. Use the project folder containing `Mac`, `Shared` and the README.

**Clone with Git**

Run in Terminal

```sh
git clone --branch v2.3.2 https://github.com/andiran/ScreenSnip.git
cd ScreenSnip
```

### Build and launch

After either method, run the following in the same Terminal window.

```sh
mkdir -p .build
zsh Mac/build.sh "$PWD/.build/ScreenSnip-Mac-2.3.2.zip"
ditto -x -k .build/ScreenSnip-Mac-2.3.2.zip .build/
```

Run `open .build` and drag 截圖遮蔽.app into Applications. Quit any earlier version before replacing it. Launch the app from Applications, then click its Dock icon for the editor or use the menu bar viewfinder to capture. Allow screen recording when prompted and relaunch if requested. A new local build may require permission again.

**Updating** — Download the new tag and follow its build instructions. The Git example checks out a tag in detached HEAD mode. With a clean working tree, run `git fetch --tags` and then `git switch --detach <new-tag>`, replacing the placeholder with the new tag.

## Editor controls

See the [illustrated guide](docs/development/guide.md#english).

- Drag to apply a solid mask on release. Keep dragging over other areas while earlier masks finish. Each solid mask applies in order. Use Command-Z to undo one at a time. When Copy becomes available, check the result before pressing Command-C. Find the tool menu and colors at the top, zoom at the bottom right and other actions under More (⋯). The arrow next to Capture offers full screen, window, last area, delay and scrolling capture.
- Toggle thumbnails at the bottom left. A dot marks an unexported image. Switching back restores the tool, zoom and scroll position.
- Hover over a thumbnail and click × to close that image. Command-W closes only the current image. Shift-Command-W closes the window. For an unsaved image, choose Save, Cancel or Discard.
- Command-click to toggle individual images or Shift-click to select a range. Right-click a selected thumbnail to copy or save that image, or delete the selection. The batch prompt shows the total and unsaved counts. Cancelling keeps the entire group. Closing the active image selects the next surviving image, or the previous one at the end. Closing with × or Command-W keeps optional capture history. Confirming Delete also removes matching originals from capture history. Files on disk stay intact.
- Drag to see pixel dimensions. Settings offers 2×, 4×, 8× or no loupe. An area capture without a delay first holds a frame of each display in memory for the loupe and the capture itself, and releases them when selection ends or is cancelled. With a delay, the loupe holds only one frame from the start of the drag and the capture is taken after the countdown.
- Crops show a preview by default. Manual redactions that exceed the undo budget always require confirmation, even with previews off. Adjust position and dimensions there. The app renders at output resolution. Select 1:1 and scroll to inspect actual pixels before applying. Cancel leaves the image intact. Change the Preview preference in Capture Settings.
- Copying keeps the image open by default (Copy Only). Capture Settings can instead ask each time or automatically discard the current document and hide the editor after copying. Save can close the current document, keep it open or close it and hide the editor. Failed quick copies and saves open the new capture in the editor.
- Undo images share a 256 MiB budget across documents. Under memory pressure the app reduces this to 32 MiB and clears capture history while retaining open documents. This budget covers undo pixels only.

## Switch languages

Click the viewfinder in the Mac menu bar, then choose **語言 / Language → English** or **繁體中文（台灣）**. With the editor open, the same submenu is available in the app menu.

Buttons, menus and messages update immediately. Your image, undo history and zoom stay in place. ScreenSnip remembers the language when you relaunch. The app name in Finder remains 截圖遮蔽. macOS controls the language of system permission prompts and the Save panel.

## Controls

| Action | Shortcut |
| --- | --- |
| Select a region or cancel | Control + Shift + 2, then drag or press Esc |
| Capture the display under the pointer | Control + Shift + 3 |
| Choose a window | Control + Shift + 4 |
| Repeat the last successful region | Control + Shift + 5 |
| Pin the editor image | Command + P |
| Capture Settings | Command + , |
| Capture an area from the editor | Command + N |
| Open an image / Paste an image | Command + O / Command + V |
| Smart Redact / Recognize Text | Command + R / Command + T |
| Style & Share | Command + E |
| Zoom in / Zoom out / Fit | Command + = / - / 0 |
| Redo | Command + Shift + Z |
| Undo / Copy / Save PNG | Command + Z / C / S |
| Close current image | Command + W |
| Close editor window | Shift + Command + W |
| Quit app | Command + Q |

Use the menu bar if a shortcut is unavailable. After capture, drag over private information with Redact (fully opaque) selected. Mosaic and blur can leave recognizable details. Crop keeps the selected area. Use Fit Width to fill the width (very narrow images stop at 800% of Fit) or Fit to review the entire image. Inspect the exported PNG before sharing.

With Always Ask enabled, press Enter (Copy Only) to copy the image and keep editing. Choose Cancel to leave the clipboard and editor unchanged. Confirming Copy and Delete from the editor (Command + C) or Style & Share hides the editor and clears the current image, its undo stack and matching capture history entry. Reopen the editor to resume other documents. Original files remain on disk. Failed copies keep the image open.

## Recording & Documents

Open this submenu from More, File or the menu bar to record GIF or MP4, join images and manage documents. For scrolling captures, see [Advanced capture](#advanced-capture). Switch documents by number or close the current document. Each has independent edits and history. A dot marks unexported items. Open documents remain in memory separately from capture history. Join all documents horizontally or vertically in opening order, with transparent padding and flattened annotations. The result opens separately.

Scrolling captures and vertical joins above 48 MP or 32,768 rows split into ordered pages of at most 24 MP and 16,384 rows each. Vertical joins are capped at 96 MP. Check each page before sharing. Right-click a page and choose **Save All Open Pages in Group** to save each open page as a separate numbered PNG. Existing names get a suffix. All pages stay open, including any that failed to save. Redaction previews show the selection and its surroundings. Coordinates start at the top left of the current page.

Recording starts after selection. Move the floating controls as needed. Finish to choose a destination or cancel to discard. GIF supports up to 15 seconds, 800 px longest side and 8 fps. Silent H.264 MP4 supports up to 10 minutes, 1920 px longest side and 24 fps. Recordings are not redacted. Temporary files are removed on normal completion or cancellation. Run `zsh Tests/run.sh --appkit --vision --window-check --recording` for synthetic encoding and test-window checks.

### Source updates

View Updates opens [GitHub Releases](https://github.com/andiran/ScreenSnip/releases). Source builds require manual updates. The signing, notarization and automatic update scripts are reserved for future binary distribution. Skip them for this version.

## Style and share

Press Command + E or open Style & Share from More to preview proportional scaling, padding, rounded corners, shadow and backgrounds. Width excludes padding. Shadows require padding. Choose transparency, white, charcoal or three gradients. Output is limited to 48 MP and 32,768 pixels per side.

Save As supports PNG, JPEG with adjustable quality (white under transparency) and TIFF. Copy uses PNG. Share passes a flattened image to your chosen macOS service. Styles apply to one export and leave the editable document intact. Command + S still saves a quick PNG.

Capture History is off by default under More or the menu bar. Enabling it keeps subsequent unredacted captures in memory for this session, including quick actions but excluding imported files. They survive editor close. The limit is 10 images and 128 MiB total. Larger individual captures are skipped. Clear manually, disable history or quit to release these references.

## Redaction colors

Press S to choose Redact. Use black, white, gray, red, yellow, green or blue, or click the color well for a custom color. Click the eyedropper, then an image pixel to sample the flattened image, including annotations. Esc cancels. Fully transparent pixels cannot be sampled.

Manual and smart redaction share the last RGB color saved locally. Black is the default. All masks are fully opaque. Changing color leaves previous edits intact and redo uses the original color of each edit.

## Smart privacy tools

Press **Command + R** or choose Smart Redact from More to analyze the current image and annotations locally with Apple Vision. Inspect the previews, uncheck false positives and choose Redact Selected. The batch applies opaque masks in the selected color in one undo step. If the original exceeds the 128 MiB undo budget this step cannot be undone.

Candidates include faces, email addresses, phone numbers, Taiwan IDs, IPv4 addresses, card numbers and some API key and token formats. Check for missed or incorrect detections before sharing. Immediate Copy, Pin and Save actions bypass scanning.

Press **Command + T** or choose Recognize Text from More to review recognized text. Select a passage and click Copy to copy it, or leave the selection empty for the entire result. ScreenSnip does not automatically save or upload recognized text. Other local software may read the clipboard.

When plugged in under normal thermal conditions with Low Power Mode off, the app can warm up Vision once after launch using synthetic text. Under the same conditions, and without a memory pressure warning, it may start local OCR before you press a shortcut. It waits 180 ms (700 ms during rapid image switches) on the active editor image (at least 8 MP, no annotations or undo/redo history) and starts at most once every 15 seconds. Switching away cancels pending background work. Face detection runs only on request.

For some images at least 4,096 px tall with dense small text, an explicit OCR or Smart Redact command also scans overlapping regions sequentially at original resolution. This can take several seconds, or more than 20 seconds for wide pages. The status bar shows progress, and Esc cancels without changing the image. The full-image pass is preserved. Review the result for misses and overlapping or repeated items, especially on mixed layouts.

Shorter images, including ordinary 4K screenshots, get no extra scans. Small monospaced text is especially easy to misread, so emails and other details may be missed. Occasionally an entire image is read in the wrong orientation. Cover anything the scan misses by hand.

OCR and Smart Redact share the latest result in memory. Edits and document switches invalidate it. Use `--vision --benchmark` for small scans, `--large-vision` for synthetic large images and `--layout-vision` for dense layouts.

Run `zsh Tests/run.sh --vision` to test OCR and detection coordinates on a synthetic image.

## Advanced capture

Open Capture Settings from More in the editor or the menu bar. Each of the four global shortcuts can use a modifier combination with a letter or digit, or be turned off. If a new shortcut is taken, the app attempts to restore the previous bindings. The menu bar identifies unavailable shortcuts.

- **Capture Window** lists apps and window titles on the current desktop. If the selected window disappears, capture stops. Pop-up menus are not included. Use an area capture for those.
- **Repeat Last Area** keeps only the last successful selection coordinates for this session. Select again if the display ID, size or scale changes.
- **Capturing an open menu**: open the menu, then press the area shortcut. The app freezes the screen before you select, so the menu stays in the capture. With a capture delay, open the menu during the countdown.
- **Capture Delay** starts after choosing a target. Choose immediate, 3, 5 or 10 seconds. Cancel from the countdown panel. The delay persists until changed.
- **Scrolling Capture** is in the menu beside Capture in the toolbar, the menu bar and File. Capture Delay does not apply. Exclude sticky headers and scroll down slowly by hand with at least 50% overlap. Check for gaps around blank areas, animations or repeating patterns. Capture stops after 120 seconds, 96 million pixels or 131,072 rows, whichever comes first. At the capacity limit, previously accepted strips are kept. Click Finish on the floating controls or Finish Recording in the menu bar when done.
- **After Capture** opens the editor by default. Copy, Pin and Save PNG skip redaction and leave the current document intact. Save prompts for a destination.

### Pins

Press Command + P or choose Pin from More to float a flattened snapshot of the editor image. Drag to move, scroll or pinch to zoom, and right-click to copy, set opacity, enable click-through or close. Use Enable Pin Interaction or Close All Pins in the menu bar to manage multiple pins.

Pins remain visible above other windows even after the editor closes or the original changes. Close sensitive pins before sharing your screen. Quitting releases all pins.

## Annotating images

After loading an image, choose from the tool menu in the toolbar or press a single key in the editor. Color and weight controls appear for the selected tool.

| Tool | Key | Action |
|---|---|---|
| Select | V | Drag a stroke, label or badge to move it. Double-click text to edit |
| Arrow, rectangle, ellipse | A, R, O | Drag from start to end |
| Text, number | T, N | Click to place a single line of text or the next badge |
| Pen, highlighter | P, H | Drag to draw freehand |
| Mosaic, blur, redact, crop | M, B, S, C | Drag a region |

Press Esc to cancel a drag or deselect. Delete or the trash button removes a selected mark. Choose color and weight before drawing or change them after selection. Weight also scales text and badges. Annotations and pixel edits share undo and redo.

Copy and Save flatten all marks into pixels. Reopening the PNG does not restore editable objects. Original label text can remain in memory or undo history during editing. Use opaque Redact for sensitive information and check the final output before sharing, especially after editing previously covered labels.

## Importing images

Open one PNG, JPEG, HEIC/HEIF or TIFF, paste an image or drop a file onto the canvas. Import reads a single still image, applies orientation and converts to sRGB. The limit is 48 million pixels and 32,768 pixels per side. You can edit local images without screen recording permission. A failed import keeps the current document. Use Save PNG to export a flattened copy.

## Closing, undo and redo

The menu bar option Clear Image on Close defaults to on. Closing releases the current image and undo history. Turning it off keeps both available via Show Editor. The Save button writes a PNG and closes the active document by default. The editor closes after the last document. Minimizing keeps the session open.

Before clearing, replacing or quitting with an unexported image, choose save, cancel or discard. Copy Only preserves the current unsaved state. Save a file if you need a lasting copy. Editing, undoing or redoing reactivates the prompt. A new edit after undo clears redo. Redo replays commands without storing additional image buffers.

Each document retains up to 30 operations and an estimated 128 MiB of pixel data, evicting the oldest entries first. An oversized edit clears previous history and cannot itself be undone. Review any warnings before copying or sharing. This budget excludes the current image and temporary rendering buffers.

## Tests

From the cloned ScreenSnip folder run

```sh
zsh Tests/run.sh
```

Run `zsh Tests/run.sh --benchmark` for 4K, 5K and 6K timings (median of three operations on synthetic images). On a Mac with a desktop session, add `--appkit` to check a private pasteboard, empty editor layout and HEIC decoding.

Add `--web-scroll` for a local WebKit page with fictional data, private pasteboard and temporary PNG round trips. Use `--stress` separately for a 96 MP workload and simulated memory pressure callbacks. Both need a desktop session. The stress test can use hundreds of MiB. To measure the test process separately from the compiler, use Instruments or run the compiled test executable under `/usr/bin/time -l`.

Tests use synthetic pixels and do not capture your desktop. On macOS 14.4 or later with a Swift 6 compiler, `--window-check` captures only the test process’s own solid-color window. AppKit and capture code live in Mac/. Image processing and undo live in Shared/.

## Privacy

OCR and privacy detection run locally and can miss sensitive details. Review the output before sharing. Optional capture history retains unredacted originals. Recordings, saved files and shared copies survive closing the editor.

- **Capture** — Screen capture and recording require screen recording access. It uses ScreenCaptureKit with audio disabled. The macOS 13 fallback starts a short stream for one frame. Capture begins from a user action. Screenshots are processed in memory.
- **Retention** — Local defaults store language, close behavior, shortcuts, delay, capture action, sidebar visibility, copy/save behavior, loupe and preview preferences. Each open document keeps its own edits. Thumbnails draw the current edits. Copy and Delete removes the current document and corresponding capture history entry after copying successfully. Other documents, independent copies and files remain. Undo data may include unredacted pixels. Closing the editor releases the document by default. Turning off the preference, minimizing or hiding retains it. Quitting ends the session. Releasing references does not guarantee secure erasure of memory or OS snapshots.
- **Sharing** — Copy requests a local-only clipboard. Other local software may read or retain copied images. Save writes a flattened PNG to your selected destination. Synced folders may upload files. Closing leaves clipboard contents and saved files untouched.
- **Network** — The app has no analytics, account system, upload service or network entitlements. The separate, optional maintainer script for notarization sends the packaged app to Apple. It is never run by the screenshot app.

## Contributing and manual checks

Report ordinary bugs with the app version, macOS version, chip and reproduction steps. Follow [SECURITY.md](SECURITY.md) for sensitive reports. Keep contributions focused, add relevant tests, describe permission changes and contribute under MIT. Use dummy data for manual checks and record untested cases.

Check that both the Dock and menu bar icons appear at launch. Close the editor, reopen it from the Dock and switch languages in the app menu. Check that the image, zoom and undo history survive a language change, and that the language persists after relaunch.

1. Launch the app and check the menu bar. Check denied permission, then allowed capture. Try all four shortcuts in another app, including Esc and multiple displays.
2. Edit a sample, copy and reopen the PNG. Inspect solid edges, crop, undo, zoom and fit.
3. Close an unexported capture with clearing enabled. Cancel, cancel a save, then try an unwritable destination. Verify the image survives each cancellation or failure. Discard and reopen the editor. It should be empty.
4. Disable automatic clearing. Close, reopen and undo. Quit with edits and cancel. Repeat, save successfully and check the resulting PNG. Relaunch and check preference persistence.
5. Enable Always Ask. Confirm Cancel leaves the clipboard untouched and Return copies while preserving edits. After Copy and Delete, reopen the editor and check that only the copied document was removed.

## License

[MIT](LICENSE) © 2026 Andiran.
