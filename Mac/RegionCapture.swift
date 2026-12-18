import AppKit
import ScreenCaptureKit
import VideoToolbox

private final class RegionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class RegionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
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
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                           width: abs(end.x - start.x), height: abs(end.y - start.y))
            .integral.intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard let selection, selection.width >= 2, selection.height >= 2 else {
            onFinish?(nil)
            return
        }
        onFinish?(selection)
    }

    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
    override func rightMouseDown(with event: NSEvent) { onFinish?(nil) }
}

@MainActor
final class RegionCapture {
    private var panels: [RegionPanel] = []
    private var legacyCapture: SingleFrameCapture?
    private let completion: (CGImage?, String?) -> Void

    init(completion: @escaping (CGImage?, String?) -> Void) {
        self.completion = completion
    }

    func begin(fullScreen: Bool) {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            completion(nil, L.permission)
            return
        }
        if fullScreen {
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main,
                  let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                completion(nil, L.noDisplay)
                return
            }
            capture(CGRect(origin: .zero, size: screen.frame.size),
                    displayID: id.uint32Value, scale: screen.backingScaleFactor)
            return
        }
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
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
                self?.finishSelection(rect, displayID: id.uint32Value, scale: screen.backingScaleFactor)
            }
            panel.contentView = view
            panel.makeFirstResponder(view)
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        guard let panel = panels.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? panels.first else {
            completion(nil, L.noDisplay)
            return
        }
        panel.makeKey()
    }

    private func finishSelection(_ rect: CGRect?, displayID: CGDirectDisplayID, scale: CGFloat) {
        guard !panels.isEmpty else { return }
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        guard let rect else {
            completion(nil, nil)
            return
        }
        capture(rect, displayID: displayID, scale: scale)
    }

    private func capture(_ rect: CGRect, displayID: CGDirectDisplayID, scale: CGFloat) {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                    throw ImageError.rendering
                }
                let ownWindows = content.windows.filter {
                    $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
                }
                let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                let configuration = SCStreamConfiguration()
                configuration.sourceRect = rect
                configuration.width = Int(rect.width * scale)
                configuration.height = Int(rect.height * scale)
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

    private func complete(_ image: CGImage?) {
        legacyCapture = nil
        completion(image, image == nil ? L.captureError : L.redactHint)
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

    private func finish(_ image: CGImage?) {
        guard let callback = completion else { return }
        completion = nil
        stream?.stopCapture(completionHandler: nil)
        stream = nil
        callback(image)
    }
}
