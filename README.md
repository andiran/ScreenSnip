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
zsh Mac/build.sh "$PWD/.build/ScreenSnip-Mac-1.0.zip"
ditto -x -k .build/ScreenSnip-Mac-1.0.zip /Applications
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
| Undo / Copy / Save PNG | Command + Z / C / S |
| Close editor / Quit app | Command + W / Q |

Use the menu bar if a shortcut is unavailable. After capture, drag over private information with Redact (opaque black) selected. Mosaic and blur can leave recognizable details. Crop keeps the selected area. Use Fit Width to fill the width (very narrow images stop at 800% of Fit) or Fit to review the entire image. Inspect the exported PNG before sharing.

## Closing and undo

The menu bar option Clear Image on Close defaults to on. Closing releases the current image and undo history. Turning it off keeps both available via Show Editor. A successful Save PNG from the editor always closes it and releases the image, whatever this option says. Minimizing keeps the session open.

Before clearing, replacing or quitting with an unexported image, choose save, cancel or discard. A successful copy also counts as export. Save a file if you need a lasting copy. Editing or undoing reactivates the prompt.

Undo retains up to 30 operations and an estimated 128 MiB of pixel data, evicting the oldest entries first. An oversized edit clears previous history and cannot itself be undone. The editor warns after such an edit. This budget excludes the current image and temporary rendering buffers.

## Tests

From the cloned ScreenSnip folder run

```sh
zsh Tests/run.sh
```

Tests use synthetic pixels and do not capture your desktop. AppKit and capture code live in Mac/. Image processing and undo live in Shared/.

## Privacy

- **Capture** — The app requests screen recording access on capture. It uses ScreenCaptureKit with audio disabled. The macOS 13 fallback starts a short stream for one frame. Capture begins from a user action. Screenshots are processed in memory.
- **Retention** — The app stores the language and close preferences in local user defaults. Undo data may include unredacted pixels. Closing the editor releases the document by default. Turning off the preference, minimizing or hiding retains it. Quitting ends the session. Releasing references does not guarantee secure erasure of memory or OS snapshots.
- **Sharing** — Copy requests a local-only clipboard. Other local software may read or retain copied images. Save writes a flattened PNG to your selected destination. Synced folders may upload files. Closing leaves clipboard contents and saved files untouched.
- **Network** — The app has no analytics, account system, upload service or network entitlements. The separate, optional maintainer script for notarization sends the packaged app to Apple. It is never run by the screenshot app.

## Contributing and manual checks

Report ordinary bugs with the app version, macOS version, chip and reproduction steps. Follow [SECURITY.md](SECURITY.md) for sensitive reports. Keep contributions focused, add relevant tests, describe permission changes and contribute under MIT. Use dummy data for manual checks and record untested cases.

Check that both the Dock and menu bar icons appear at launch. Close the editor, reopen it from the Dock and switch languages in the toolbar. Check that the image, zoom and undo history survive a language change, and that the language persists after relaunch.

1. Launch the app and check the menu bar. Check denied permission, then allowed capture. Try both shortcuts in another app, including Esc and multiple displays.
2. Edit a sample, copy and reopen the PNG. Inspect solid edges, crop, undo, zoom and fit.
3. Close an unexported capture with clearing enabled. Cancel, cancel a save, then try an unwritable destination. Verify the image survives each cancellation or failure. Discard and reopen the editor. It should be empty.
4. Disable automatic clearing. Close, reopen and undo. Quit with edits and cancel. Repeat, save successfully and check the resulting PNG. Relaunch and check preference persistence.
5. Copy, close and reopen with clearing enabled. Verify an empty editor. Check the clipboard separately with dummy data.

## License

[MIT](LICENSE) © 2026 Andiran.
