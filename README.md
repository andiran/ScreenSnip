# ScreenSnip · 截圖遮蔽

截圖、遮住個資，安心分享

[繁體中文](README.zh-TW.md) · [Privacy](#privacy) · [Security](SECURITY.md) · [Changes](CHANGELOG.md)

A native macOS menu bar app for capturing a screen region, covering sensitive details and sharing a flattened PNG. It runs on Apple silicon and Intel Macs with macOS 13 or later. The interface supports Traditional Chinese (Taiwan) and English. On first launch it follows your system language: Chinese systems get Traditional Chinese, all others get English.

<img src="docs/screenshot-en.png" width="720" alt="ScreenSnip editor with the email, phone and address of a made-up record covered in black">

The screenshot uses made-up data.

> [!IMPORTANT]
> Builds use a local ad hoc signature and are not signed with a Developer ID or notarized by Apple.

## Get started

**GitHub does not provide a prebuilt App or App ZIP download. You must build ScreenSnip from source on your own Mac.** The ZIP referenced in the commands below is generated locally during the build and then extracted to install the app. GitHub’s “Download ZIP” contains source code, which also needs to be built.

**You do not need to install the full Xcode app. Xcode Command Line Tools with a macOS 14 or newer SDK are sufficient to build ScreenSnip on your Mac.** Once built, ScreenSnip runs as a standalone app without opening any developer tools. Open Terminal in Applications → Utilities, run the following command and wait for installation to finish before continuing. Skip this step if the tools are already installed.

```sh
xcode-select --install
```

### Get the source

Choose either method.

**Download the source ZIP from GitHub**

1. On this repository’s page, select **Code → Download ZIP**.
2. Open Downloads in Finder and double-click the ZIP to extract it.
3. The default folder name is **ScreenSnip-main**. In Terminal, enter that folder.

```sh
cd ~/Downloads/ScreenSnip-main
```

If the folder name or location differs, type `cd ` with a trailing space, drag the extracted folder into Terminal and press Return. Use the project folder containing `Mac`, `Shared` and the README.

**Clone with Git**

Run in Terminal

```sh
git clone https://github.com/andiran/ScreenSnip.git
cd ScreenSnip
```

### Build and launch

After either method, run the following in the same Terminal window.

```sh
mkdir -p .build
zsh Mac/build.sh "$PWD/.build/ScreenSnip-Mac-2.1.5.zip"
ditto -x -k .build/ScreenSnip-Mac-2.1.5.zip /Applications
```

Launch 截圖遮蔽.app from Applications. The app starts without an editor window. Click its Dock icon to open the editor or use the viewfinder in the menu bar. Both icons stay available after you close the window. Allow screen recording when prompted and relaunch if requested.

To update, quit the app. If you cloned with Git, run `git pull` in the project folder and repeat the build commands. If you used Download ZIP, download the latest source again, extract it, enter the new folder and repeat the build commands. The Download ZIP method does not support `git pull`. The build uses an ad hoc signature, so macOS may ask for screen recording access again. If capture fails after an update, remove 截圖遮蔽 from the Screen Recording list in System Settings and allow it again.

## Switch languages

In the editor toolbar, open the language picker immediately to the left of Copy and choose **English** or **繁體中文（台灣）**.

You can also click the viewfinder in the Mac menu bar, then choose **語言 / Language → English** or **繁體中文（台灣）**. With the editor open, the same submenu is available in the app menu.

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
| Open an image / Paste an image | Command + O / Command + V |
| Redo | Command + Shift + Z |
| Undo / Copy / Save PNG | Command + Z / C / S |
| Close editor / Quit app | Command + W / Q |

Use the menu bar if a shortcut is unavailable. After capture, drag over private information with Redact (fully opaque) selected. Mosaic and blur can leave recognizable details. Crop keeps the selected area. Use Fit Width to fill the width (very narrow images stop at 800% of Fit) or Fit to review the entire image. Inspect the exported PNG before sharing.

Press Enter (Copy Only) to copy the image and keep editing. Choose Cancel to leave the clipboard and editor unchanged. Confirming Copy and Delete from the editor (Command + C) or Style & Share hides the editor and clears the current image, its undo stack and matching capture history entry. Reopen the editor to resume other documents. Original files remain on disk. Failed copies keep the image open.

## Recording & Documents

Open this submenu from More, File or the menu bar. Switch documents by number or close the current document. Each has independent edits and history. A dot marks unexported items. Open documents remain in memory separately from capture history. Join all documents horizontally or vertically in opening order, with transparent padding and flattened annotations. The result opens separately.

For scrolling captures, exclude sticky headers and scroll down slowly by hand with at least 50% overlap. Check for gaps around blank areas, animations or repeating patterns. Capture stops after 120 seconds or at the image size limit.

Recording starts after selection. Move the floating controls as needed. Finish to choose a destination or cancel to discard. GIF supports up to 15 seconds, 800 px longest side and 8 fps. Silent H.264 MP4 supports up to 10 minutes, 1920 px longest side and 24 fps. Recordings are not redacted. Temporary files are removed on normal completion or cancellation. Run `zsh Tests/run.sh --appkit --vision --window-check --recording` for synthetic encoding and test-window checks.

### Releases and updates

Maintainers with a Developer ID Application identity and notary profile can run `zsh Mac/release.sh KEYCHAIN_PROFILE` to test, build, sign, notarize and verify. Increment CFBundleVersion for each release. Publish the verified ScreenSnip-Mac.zip and checksum from .build/releases as GitHub release assets separately.

View Updates opens GitHub Releases. Automatic updates are off by default. For a signed release in /Applications, run `zsh Mac/automatic-updates.sh enable` to install a daily per-user LaunchAgent or use `disable` to remove it. The external helper downloads from GitHub while the app is closed and checks the matching Developer ID team, bundle ID, system assessment and increasing build number before replacing it. Local ad hoc builds require source updates.

## Style and share

Press Command + E or use the toolbar share button to preview proportional scaling, padding, rounded corners, shadow and backgrounds. Width excludes padding. Shadows require padding. Choose transparency, white, charcoal or three gradients. Output is limited to 48 MP and 32,768 pixels per side.

Save As supports PNG, JPEG with adjustable quality (white under transparency) and TIFF. Copy uses PNG. Share passes a flattened image to your chosen macOS service. Styles apply to one export and leave the editable document intact. Command + S still saves a quick PNG.

Capture History is off by default under More or the menu bar. Enabling it keeps subsequent unredacted captures in memory for this session, including quick actions but excluding imported files. They survive editor close. The limit is 10 images and 128 MiB total. Larger individual captures are skipped. Clear manually, disable history or quit to release these references.

## Redaction colors

Press S to choose Redact. Use black, white, gray, red, yellow, green or blue, or click the color well for a custom color. Click the eyedropper, then an image pixel to sample the flattened image, including annotations. Esc cancels. Fully transparent pixels cannot be sampled.

Manual and smart redaction share the last RGB color saved locally. Black is the default. All masks are fully opaque. Changing color leaves previous edits intact and redo uses the original color of each edit.

## Smart privacy tools

Press **Command + R** or click the shield in the editor to analyze the current image and annotations locally with Apple Vision. Inspect the previews, uncheck false positives and choose Redact Selected. The batch applies opaque masks in the selected color in one undo step. If the original exceeds the 128 MiB undo budget this step cannot be undone.

Candidates include faces, email addresses, phone numbers, Taiwan IDs, IPv4 addresses, card numbers and some API key and token formats. Check for missed or incorrect detections before sharing. Immediate Copy, Pin and Save actions bypass scanning.

Press **Command + T** to review recognized text. Select a passage and click Copy to copy it, or leave the selection empty for the entire result. ScreenSnip does not automatically save or upload recognized text. Other local software may read the clipboard.

Run `zsh Tests/run.sh --vision` to test OCR and detection coordinates on a synthetic image.

## Advanced capture

Open Capture Settings from More in the editor or the menu bar. Each of the four global shortcuts can use a modifier combination with a letter or digit, or be turned off. If a new shortcut is taken, the app attempts to restore the previous bindings. The menu bar identifies unavailable shortcuts.

- **Capture Window** lists apps and window titles on the current desktop. If the selected window disappears, capture stops.
- **Repeat Last Area** keeps only the last successful selection coordinates for this session. Select again if the display ID, size or scale changes.
- **Capture Delay** starts after choosing a target. Choose immediate, 3, 5 or 10 seconds. Cancel from the countdown panel. The delay persists until changed.
- **After Capture** opens the editor by default. Copy, Pin and Save PNG skip redaction and leave the current document intact. Save prompts for a destination.

### Pins

Press Command + P or the pin button to float a flattened snapshot of the editor image. Drag to move, scroll or pinch to zoom, and right-click to copy, set opacity, enable click-through or close. Use Enable Pin Interaction or Close All Pins in the menu bar to manage multiple pins.

Pins remain visible above other windows even after the editor closes or the original changes. Close sensitive pins before sharing your screen. Quitting releases all pins.

## Annotating images

After loading an image, choose a toolbar tool or press a single key in the editor.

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

The menu bar option Clear Image on Close defaults to on. Closing releases the current image and undo history. Turning it off keeps both available via Show Editor. Save PNG closes the active document. The editor closes after the last document. Minimizing keeps the session open.

Before clearing, replacing or quitting with an unexported image, choose save, cancel or discard. A successful copy also counts as export. Save a file if you need a lasting copy. Editing, undoing or redoing reactivates the prompt. A new edit after undo clears redo. Redo replays commands without storing additional image buffers.

Undo retains up to 30 operations and an estimated 128 MiB of pixel data, evicting the oldest entries first. An oversized edit clears previous history and cannot itself be undone. The editor warns after such an edit. This budget excludes the current image and temporary rendering buffers.

## Tests

From the cloned ScreenSnip folder run

```sh
zsh Tests/run.sh
```

Run `zsh Tests/run.sh --benchmark` for 4K, 5K and 6K timings (median of three operations on synthetic images). On a Mac with a desktop session, add `--appkit` to check a private pasteboard, empty editor layout and HEIC decoding.

Tests use synthetic pixels and do not capture your desktop. On macOS 14.4 or later with a Swift 6 compiler, `--window-check` captures only the test process’s own solid-color window. AppKit and capture code live in Mac/. Image processing and undo live in Shared/.

## Privacy

- **Capture** — The app requests screen recording access on capture. It uses ScreenCaptureKit with audio disabled. The macOS 13 fallback starts a short stream for one frame. Capture begins from a user action. Screenshots are processed in memory.
- **Retention** — The app stores the language, close preferences, shortcuts, delay and capture action in local user defaults. Undo data may include unredacted pixels. Closing the editor releases the document by default. Turning off the preference, minimizing or hiding retains it. Quitting ends the session. Releasing references does not guarantee secure erasure of memory or OS snapshots.
- **Sharing** — Copy requests a local-only clipboard. Other local software may read or retain copied images. Save writes a flattened PNG to your selected destination. Synced folders may upload files. Closing leaves clipboard contents and saved files untouched.
- **Network** — The app has no analytics, account system, upload service or network entitlements. The separate, optional maintainer script for notarization sends the packaged app to Apple. It is never run by the screenshot app.

## Contributing and manual checks

Report ordinary bugs with the app version, macOS version, chip and reproduction steps. Follow [SECURITY.md](SECURITY.md) for sensitive reports. Keep contributions focused, add relevant tests, describe permission changes and contribute under MIT. Use dummy data for manual checks and record untested cases.

Check that both the Dock and menu bar icons appear at launch. Close the editor, reopen it from the Dock and switch languages in the toolbar. Check that the image, zoom and undo history survive a language change, and that the language persists after relaunch.

1. Launch the app and check the menu bar. Check denied permission, then allowed capture. Try all four shortcuts in another app, including Esc and multiple displays.
2. Edit a sample, copy and reopen the PNG. Inspect solid edges, crop, undo, zoom and fit.
3. Close an unexported capture with clearing enabled. Cancel, cancel a save, then try an unwritable destination. Verify the image survives each cancellation or failure. Discard and reopen the editor. It should be empty.
4. Disable automatic clearing. Close, reopen and undo. Quit with edits and cancel. Repeat, save successfully and check the resulting PNG. Relaunch and check preference persistence.
5. Copy, close and reopen with clearing enabled. Verify an empty editor. Check the clipboard separately with dummy data.

## License

[MIT](LICENSE) © 2026 Andiran.
