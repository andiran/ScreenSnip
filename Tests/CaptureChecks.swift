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

// A synthetic screen: white, with a red block near the top left and a blue one near the bottom right.
@MainActor private func syntheticScreen(_ screen: NSScreen) -> CGImage {
    let scale = screen.backingScaleFactor
    let w = Int(screen.frame.width * scale), h = Int(screen.frame.height * scale)
    let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 40, y: screen.frame.height - 90, width: 60, height: 30))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: screen.frame.width - 60, y: 0, width: 60, height: 30))
    return context.makeImage()!
}

private func color(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
    var value = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &value, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: -x, y: y + 1 - image.height, width: image.width, height: image.height))
    return value
}

// The overlay takes focus and closes any open menu, so the result must come from the earlier frame.
@MainActor func checkFrozenCapture() {
    guard let screen = NSScreen.main,
          let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { return }
    let frame = syntheticScreen(screen), size = screen.frame.size, scale = screen.backingScaleFactor
    let red: [UInt8] = [255, 0, 0, 255], blue: [UInt8] = [0, 0, 255, 255], white: [UInt8] = [255, 255, 255, 255]
    for (rect, corner, last) in [(CGRect(x: 40, y: 60, width: 80, height: 30), red, white),
                                 (CGRect(x: size.width - 60, y: size.height - 30, width: 60, height: 30), blue, blue)] {
        var results: [(CGImage?, CaptureArea?)] = []
        let capture = RegionCapture(delay: 0) { image, _, area in results.append((image, area)) }
        capture.selectRegion([id: frame])
        capture.finishSelection(rect, displayID: id, size: size, scale: scale)
        capture.finishSelection(rect, displayID: id, size: size, scale: scale)
        precondition(results.isEmpty)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        precondition(results.count == 1 && results[0].1?.rect == rect)
        let image = results[0].0!
        precondition(image.width == Int(rect.width * scale) && image.height == Int(rect.height * scale))
        // The crop owns its pixels instead of keeping the whole screen alive.
        precondition(image.bytesPerRow < frame.bytesPerRow)
        precondition(color(image, 0, 0) == corner && color(image, image.width - 1, image.height - 1) == last)
    }
    var cancelled = 0
    let capture = RegionCapture(delay: 0) { image, _, area in precondition(image == nil && area == nil); cancelled += 1 }
    capture.selectRegion([id: frame])
    capture.finishSelection(nil, displayID: id, size: size, scale: scale)
    precondition(cancelled == 1)
    let other = CaptureArea(displayID: id, size: CGSize(width: size.width + 1, height: size.height), scale: scale,
                            rect: CGRect(x: 0, y: 0, width: 10, height: 10))
    precondition(RegionCapture.crop(frame, to: other) == nil)
    print("PASS: area capture uses the frame from before the overlay, with exact edges and cancellation")
}

#if compiler(>=6.0)
import ScreenCaptureKit

// Checks that the frozen screen is drawn upright and aligned behind the selection overlay.
@available(macOS 14.4, *)
@MainActor func checkFrozenOverlay() {
    guard let screen = NSScreen.main,
          let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { return }
    let capture = RegionCapture(delay: 0) { _, _, _ in }
    capture.selectRegion([id: syntheticScreen(screen)])
    let number = NSApp.windows.first { $0.isVisible && $0.level == .screenSaver && $0.frame == screen.frame }!.windowNumber
    var result: Result<CGImage, Error>?
    Task {
        do {
            try await Task.sleep(for: .milliseconds(300))
            let content = try await SCShareableContent.currentProcess
            guard let target = content.windows.first(where: { Int($0.windowID) == number }) else { throw ImageError.rendering }
            let configuration = SCStreamConfiguration()
            configuration.showsCursor = false
            let filter = RegionCapture.configureWindow(target, displays: content.displays, configuration: configuration)
            result = .success(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration))
        } catch { result = .failure(error) }
    }
    let deadline = Date().addingTimeInterval(10)
    while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
    capture.finishSelection(nil, displayID: id, size: screen.frame.size, scale: screen.backingScaleFactor)
    guard case let .success(image) = result else { fatalError("Overlay capture: \(String(describing: result))") }
    let scale = screen.backingScaleFactor
    let block = color(image, Int(70 * scale), Int(75 * scale)), page = color(image, Int(70 * scale), Int(200 * scale))
    let footer = color(image, image.width - Int(30 * scale), image.height - Int(15 * scale))
    // Dimmed by the overlay, but still recognizable and in place.
    precondition(block[0] > 120 && block[1] < 90 && block[2] < 90, "\(block)")
    precondition(page.prefix(3).allSatisfy { $0 > 150 && $0 < 240 }, "\(page)")
    precondition(footer[2] > 120 && footer[0] < 90 && footer[1] < 90, "\(footer)")
    print("PASS: frozen screen is upright and aligned behind the selection overlay")
}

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
