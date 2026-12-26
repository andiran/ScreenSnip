import AppKit

func checkCaptureSettings() {
    let suite = "ScreenSnip.capture." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var value = CaptureSettings.load(defaults)
    precondition(value.valid && value.delay == 0 && value.action == .edit)
    precondition(CaptureMode.allCases.map { value[$0].title } == ["⌃⇧2", "⌃⇧3", "⌃⇧4", "⌃⇧5"])
    precondition(CaptureShortcut.keys.count == CaptureShortcut.codes.count)
    precondition(Set(CaptureShortcut.codes).count == CaptureShortcut.keys.count)
    value.shortcuts[0] = CaptureShortcut(modifier: 3, key: 19)
    value.shortcuts[1].key = -1
    value.shortcuts[2].key = -1
    for delay in CaptureSettings.delays {
        for action in CaptureAction.allCases {
            value.delay = delay
            value.action = action
            value.save(defaults)
            precondition(CaptureSettings.load(defaults) == value)
        }
    }
    value.shortcuts[1] = value.shortcuts[0]
    precondition(!value.valid)
    value.shortcuts[1].key = 200
    precondition(!value.valid)
    defaults.set(try! JSONEncoder().encode(value), forKey: "captureSettings")
    precondition(CaptureSettings.load(defaults) == CaptureSettings())
    defaults.set(Data([1, 2, 3]), forKey: "captureSettings")
    precondition(CaptureSettings.load(defaults) == CaptureSettings())
    print("PASS: capture defaults, delay/actions, disabled and duplicate shortcuts, preference recovery")

    let size = CGSize(width: 1600, height: 1000)
    let previous = CaptureArea(displayID: 42, size: size, scale: 2,
                               rect: CGRect(x: 1400, y: 940, width: 200, height: 60))
    precondition(previous.matches(displayID: 42, size: size, scale: 2))
    precondition(!previous.matches(displayID: 41, size: size, scale: 2))
    precondition(!previous.matches(displayID: 42, size: size, scale: 1))
    precondition(!previous.matches(displayID: 42, size: CGSize(width: 800, height: 500), scale: 2))
    let outside = CaptureArea(displayID: 42, size: size, scale: 2, rect: previous.rect.offsetBy(dx: 1, dy: 0))
    precondition(!outside.matches(displayID: 42, size: size, scale: 2))
    print("PASS: previous area checks display identity, resolution, scale and edge bounds")
}

@MainActor func checkCaptureControls(image: CGImage, board: NSPasteboard) throws {
    let dialog = CaptureSettingsDialog()
    var settings = CaptureSettings()
    settings.action = .pin
    settings.delay = 5
    settings.shortcuts[0].key = -1
    settings.shortcuts[1] = CaptureShortcut(modifier: 7, key: 35)
    dialog.set(settings)
    precondition(dialog.value == settings)
    dialog.set(CaptureSettings())
    precondition(dialog.value == CaptureSettings())
    let countdown = CaptureCountdown()
    var results: [Bool] = []
    countdown.start(seconds: 0) { results.append($0) }
    countdown.start(seconds: 10) { results.append($0) }
    countdown.stop()
    countdown.stop()
    precondition(results == [true, false])
    print("PASS: settings controls round-trip and countdown cancellation exactly once")

    let pins = PinnedImages()
    pins.pin(image)
    pins.pin(image)
    precondition(pins.panels.count == 2)
    let first = pins.panels[0]
    let before = first.frame.size
    first.zoom(by: 1.25)
    precondition(first.frame.width > before.width && first.level == .floating)
    let menu = first.actions()
    let option = menu.items.compactMap(\.submenu).first!.items.first { $0.tag == 60 }!
    _ = NSApp.sendAction(option.action!, to: option.target, from: option)
    precondition(abs(first.alphaValue - 0.6) < 0.01)
    first.ignoresMouseEvents = true
    pins.enableInteraction()
    precondition(!first.ignoresMouseEvents)
    first.close()
    precondition(pins.panels.count == 1)
    pins.closeAll()
    precondition(pins.panels.isEmpty)
    try PNGClipboard.write(RedactionImage(image).pngData(), to: board)
    guard let data = board.data(forType: .png) else { preconditionFailure("Missing PNG") }
    let copied = try ImageInput.data(data).decode()
    precondition(pixels(copied) == pixels(image))
    print("PASS: multiple floating pins, zoom, opacity, interaction, release and private clipboard PNG")
}

#if compiler(>=6.0)
import ScreenCaptureKit

// Optional integration test. Only request our own synthetic window, never the display.
@available(macOS 14.4, *)
@MainActor func checkWindowCapture() {
    let panel = NSPanel(contentRect: CGRect(x: 100, y: 100, width: 240, height: 120),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.backgroundColor = NSColor(srgbRed: 0.08, green: 0.8, blue: 0.12, alpha: 1)
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.orderFrontRegardless()
    panel.display()
    defer { panel.close() }
    var result: Result<CGImage, Error>?
    Task {
        do {
            try await Task.sleep(for: .milliseconds(200))
            let content = try await SCShareableContent.currentProcess
            guard let target = content.windows.first(where: { Int($0.windowID) == panel.windowNumber }) else {
                throw ImageError.rendering
            }
            let configuration = SCStreamConfiguration()
            let filter = RegionCapture.configureWindow(target, displays: content.displays, configuration: configuration)
            configuration.showsCursor = false
            configuration.capturesAudio = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            if CommandLine.arguments.contains("--recording") {
                var verified = false
                let recorder = Recording(mode: .movie) { _, url, _ in
                    if let url, let bytes = try? Data(contentsOf: url) {
                        verified = bytes.count > 100 && bytes.range(of: Data("ftyp".utf8)) != nil
                    }
                }
                try await recorder.startStream(filter, config: configuration)
                try await Task.sleep(for: .milliseconds(550))
                panel.backgroundColor = .systemBlue
                panel.display()
                try await Task.sleep(for: .milliseconds(550))
                recorder.finish()
                for _ in 0..<60 {
                    if verified { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                precondition(verified)
                print("PASS: live ScreenCaptureKit stream of our synthetic panel encoded as MP4")
            }
            result = .success(image)
        } catch { result = .failure(error) }
    }
    let deadline = Date().addingTimeInterval(10)
    while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
    guard case let .success(image) = result else { fatalError("Window capture: \(String(describing: result))") }
    precondition(image.width == 2 * image.height && image.width >= 240)
    let bytes = pixels(image)
    let center = (height / 2 * width + width / 2) * 4
    precondition(bytes[center + 1] > 150 && bytes[center] < 100 && bytes[center + 2] < 100)
    print("PASS: ScreenCaptureKit captured the synthetic window with correct size and center color")
}
#endif
