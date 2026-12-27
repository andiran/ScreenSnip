import AppKit
import ScreenCaptureKit
import VideoToolbox

private final class RegionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class RegionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    private let zoom = EditorPreferences.load().magnification
    private var pointer = CGPoint.zero
    private var sample: CGImage?
    private var capture: SingleFrameCapture?
    private var start: CGPoint?
    private var selection: CGRect?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.24).setFill()
        bounds.fill(using: .copy)
        if let selection {
            NSColor.black.withAlphaComponent(0.01).setFill()
            selection.fill(using: .copy)
            NSColor.white.setStroke()
            NSBezierPath(rect: selection).stroke()
            let scale = window?.backingScaleFactor ?? 1
            let pixels = selection.applying(CGAffineTransform(scaleX: scale, y: scale))
            SelectionLoupe.draw(at: pointer, pixels: pixels, visible: bounds,
                                magnification: sample == nil ? 0 : zoom) { _ in
                guard let sample else { return }
                NSImage(cgImage: sample, size: .zero).draw(in: bounds, from: .zero, operation: .sourceOver,
                    fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        // Keep a single transient frame for the loupe, separate from the final capture.
        guard zoom > 0, let screen = window?.screen, let id = screen.displayID else { return }
        Task { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let self, window?.isVisible == true, start != nil,
                  let display = content.displays.first(where: { $0.displayID == id }) else { return }
            let own = content.windows.filter { $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier }
            let config = SCStreamConfiguration()
            config.width = Int(bounds.width * screen.backingScaleFactor)
            config.height = Int(bounds.height * screen.backingScaleFactor)
            config.showsCursor = false
            config.capturesAudio = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            capture = SingleFrameCapture { [weak self] image in
                self?.sample = image
                self?.needsDisplay = true
            }
            capture?.begin(filter: SCContentFilter(display: display, excludingWindows: own), configuration: config)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        pointer = end
        selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                           width: abs(end.x - start.x), height: abs(end.y - start.y))
            .integral.intersection(bounds)
        needsDisplay = true
    }

    private func finish(_ rect: CGRect?) {
        start = nil
        capture?.cancel()
        sample = nil
        onFinish?(rect)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard let selection, selection.width >= 2, selection.height >= 2 else {
            finish(nil)
            return
        }
        finish(selection)
    }

    override func cancelOperation(_ sender: Any?) { finish(nil) }
    override func rightMouseDown(with event: NSEvent) { finish(nil) }
}

@MainActor
final class RegionCapture {
    private var panels: [RegionPanel] = []
    private var legacyCapture: SingleFrameCapture?
    private let completion: (CGImage?, String?, CaptureArea?) -> Void
    private let delay: Int
    private let countdown = CaptureCountdown()
    private var selection: CaptureArea?
    var onArea: ((CaptureArea) -> Void)?

    private enum Target {
        case display(CaptureArea)
        case window(CGWindowID, pid_t)
    }

    init(delay: Int, completion: @escaping (CGImage?, String?, CaptureArea?) -> Void) {
        self.delay = delay
        self.completion = completion
    }

    func begin(_ mode: CaptureMode, lastArea: CaptureArea?) {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            completion(nil, L.permission, nil)
            return
        }
        switch mode {
        case .screen:
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main,
                  let id = screen.displayID else {
                completion(nil, L.noDisplay, nil)
                return
            }
            schedule(.display(CaptureArea(displayID: id, size: screen.frame.size, scale: screen.backingScaleFactor,
                                          rect: CGRect(origin: .zero, size: screen.frame.size))))
        case .window: chooseWindow()
        case .lastArea:
            guard let lastArea, isCurrent(lastArea) else { completion(nil, L.lastAreaError, nil); return }
            schedule(.display(lastArea))
        case .area: selectRegion()
        }
    }

    private func isCurrent(_ area: CaptureArea) -> Bool {
        NSScreen.screens.contains { screen in
            guard let id = screen.displayID else { return false }
            return area.matches(displayID: id, size: screen.frame.size, scale: screen.backingScaleFactor)
        }
    }

    private func selectRegion() {
        for screen in NSScreen.screens {
            guard let id = screen.displayID else {
                continue
            }
            let panel = RegionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.setFrame(screen.frame, display: false)
            let view = RegionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onFinish = { [weak self] rect in
                self?.finishSelection(rect, displayID: id, size: screen.frame.size, scale: screen.backingScaleFactor)
            }
            panel.contentView = view
            panel.makeFirstResponder(view)
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        guard let panel = panels.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? panels.first else {
            completion(nil, L.noDisplay, nil)
            return
        }
        panel.makeKey()
    }

    private func finishSelection(_ rect: CGRect?, displayID: CGDirectDisplayID, size: CGSize, scale: CGFloat) {
        guard !panels.isEmpty else { return }
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        guard let rect else { completion(nil, nil, nil); return }
        let area = CaptureArea(displayID: displayID, size: size, scale: scale, rect: rect)
        if let onArea { onArea(area); return }
        selection = area
        schedule(.display(area))
    }

    private func chooseWindow() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                let windows = content.windows.filter { window in
                    guard let owner = window.owningApplication else { return false }
                    return owner.processID != ProcessInfo.processInfo.processIdentifier && window.windowLayer == 0 &&
                        window.frame.width >= 2 && window.frame.height >= 2
                }.sorted { ($0.owningApplication?.applicationName ?? "") < ($1.owningApplication?.applicationName ?? "") }
                guard !windows.isEmpty else {
                    completion(nil, L.text("沒有可擷取的視窗。", "No available windows."), nil)
                    return
                }
                let picker = NSPopUpButton(frame: CGRect(x: 0, y: 0, width: 390, height: 28))
                for (i, window) in windows.enumerated() {
                    let app = window.owningApplication?.applicationName ?? ""
                    let title = window.title.flatMap { $0.isEmpty ? nil : $0 } ?? "\(Int(window.frame.width)) × \(Int(window.frame.height))"
                    picker.addItem(withTitle: "\(i + 1). \(app) — \(title.prefix(75))")
                }
                let alert = NSAlert()
                alert.messageText = CaptureMode.window.title
                alert.informativeText = L.text("只擷取選定視窗，不包含上方遮擋的其他視窗。",
                                                "Only the selected window will be captured, even if another window covers it.")
                alert.accessoryView = picker
                alert.addButton(withTitle: L.text("擷取", "Capture"))
                alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
                let previousApp = NSWorkspace.shared.frontmostApplication
                NSApp.activate(ignoringOtherApps: true)
                let response = alert.runModal()
                if previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    previousApp?.activate(options: [])
                }
                guard response == .alertFirstButtonReturn, windows.indices.contains(picker.indexOfSelectedItem) else {
                    completion(nil, nil, nil)
                    return
                }
                let window = windows[picker.indexOfSelectedItem]
                guard let owner = window.owningApplication else { complete(nil); return }
                schedule(.window(window.windowID, owner.processID))
            } catch { complete(nil) }
        }
    }

    private func schedule(_ target: Target) {
        countdown.start(seconds: delay) { [weak self] proceed in
            guard let self else { return }
            if proceed { self.capture(target) } else { self.completion(nil, nil, nil) }
        }
    }

    private func capture(_ target: Target) {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let filter: SCContentFilter
                let configuration = SCStreamConfiguration()
                switch target {
                case let .display(area):
                    guard isCurrent(area),
                          let display = content.displays.first(where: { $0.displayID == area.displayID }) else {
                        completion(nil, L.lastAreaError, nil)
                        return
                    }
                    let ownWindows = content.windows.filter {
                        $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
                    }
                    filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                    configuration.sourceRect = area.rect
                    configuration.width = Int(area.rect.width * area.scale)
                    configuration.height = Int(area.rect.height * area.scale)
                case let .window(id, pid):
                    guard let window = content.windows.first(where: {
                        $0.windowID == id && $0.owningApplication?.processID == pid && $0.windowLayer == 0
                    }) else {
                        completion(nil, L.text("視窗已關閉或不在目前桌面。", "The window is no longer on this desktop."), nil)
                        return
                    }
                    filter = Self.configureWindow(window, displays: content.displays, configuration: configuration)
                }
                configuration.showsCursor = false
                configuration.capturesAudio = false
                configuration.pixelFormat = kCVPixelFormatType_32BGRA
                if #available(macOS 14, *) {
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                          configuration: configuration)
                    complete(image)
                } else {
                    let capture = SingleFrameCapture { [weak self] image in self?.complete(image) }
                    legacyCapture = capture
                    capture.begin(filter: filter, configuration: configuration)
                }
            } catch {
                complete(nil)
            }
        }
    }

    static func configureWindow(_ window: SCWindow, displays: [SCDisplay],
                                configuration: SCStreamConfiguration) -> SCContentFilter {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale: CGFloat
        if #available(macOS 14, *) {
            scale = CGFloat(filter.pointPixelScale)
            configuration.ignoreShadowsSingleWindow = true
        } else {
            let display = displays.first { $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) }
            scale = NSScreen.screens.first { $0.displayID == display?.displayID }?.backingScaleFactor ?? 1
        }
        configuration.width = max(1, Int((window.frame.width * scale).rounded()))
        configuration.height = max(1, Int((window.frame.height * scale).rounded()))
        return filter
    }

    private func complete(_ image: CGImage?) {
        legacyCapture = nil
        completion(image, image == nil ? L.captureError : L.redactHint, image == nil ? nil : selection)
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

// macOS 13 uses a short-lived stream because the screenshot API starts in macOS 14.
private final class SingleFrameCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var completion: ((CGImage?) -> Void)?

    init(completion: @escaping (CGImage?) -> Void) {
        self.completion = completion
    }

    func begin(filter: SCContentFilter, configuration: SCStreamConfiguration) {
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
            stream.startCapture { [weak self] error in
                if error != nil { DispatchQueue.main.async { self?.finish(nil) } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.finish(nil) }
        } catch {
            finish(nil)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard completion != nil, let buffer = sample.imageBuffer,
              let frames = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let status = frames.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue else { return }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        finish(image)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in self?.finish(nil) }
    }

    func cancel() { finish(nil) }

    private func finish(_ image: CGImage?) {
        guard let callback = completion else { return }
        completion = nil
        stream?.stopCapture(completionHandler: nil)
        stream = nil
        callback(image)
    }
}
