import AppKit
import ScreenCaptureKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

enum RecordMode: Int, CaseIterable {
    case scroll, gif, movie
    var label: String {
        switch self {
        case .scroll: return L.text("捲動長截圖", "Scrolling Capture")
        case .gif: return L.text("錄製 GIF", "Record GIF")
        case .movie: return L.text("螢幕錄影 MP4", "Record MP4")
        }
    }
    var fps: Int { self == .scroll ? 4 : (self == .gif ? 8 : 24) }
}

final class FrameEncoder {
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var start: CMTime?
    private var frames: [(CGImage, Double)] = []
    private var sequence = ScrollSequence()
    let mode: RecordMode
    let url: URL
    private(set) var count = 0
    var full: Bool { frames.count >= 120 || count >= 30000 }

    init(_ mode: RecordMode, url: URL, width: Int, height: Int) throws {
        self.mode = mode
        self.url = url
        if mode == .movie {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw ImageError.encoding }
            writer.add(input)
            guard writer.startWriting() else { throw ImageError.encoding }
            self.writer = writer
            self.input = input
        }
    }

    func append(_ sample: CMSampleBuffer) throws {
        let time = sample.presentationTimeStamp
        if let writer, let input {
            guard writer.status == .writing else { throw ImageError.encoding }
            guard input.isReadyForMoreMediaData else { return }
            if start == nil { writer.startSession(atSourceTime: time); start = time }
            guard input.append(sample) else { throw ImageError.encoding }
            count += 1
        } else if let buffer = sample.imageBuffer {
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
            guard let image else { throw ImageError.rendering }
            if mode == .scroll {
                try sequence.append(image)
                count = sequence.strips.count
            } else {
                frames.append((try Stitch.combine([image]), time.seconds))
                count = frames.count
            }
        }
    }

    func finish(duration: Double? = nil) async throws -> [CGImage]? {
        guard count > 0 else { throw ImageError.encoding }
        if let writer {
            if let duration, let start { writer.endSession(atSourceTime: start + CMTime(seconds: duration, preferredTimescale: 600)) }
            input?.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw ImageError.encoding }
        } else if mode == .gif {
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
            else { throw ImageError.encoding }
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for (i, frame) in frames.enumerated() {
                let duration = i + 1 < frames.count ? frames[i+1].1 - frame.1 : max(0.125, (duration ?? 0) - (frame.1 - frames[0].1))
                let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: max(0.1, duration)]]
                CGImageDestinationAddImage(destination, frame.0, props as CFDictionary)
            }
            guard CGImageDestinationFinalize(destination) else { throw ImageError.encoding }
        } else { return try sequence.finish() }
        return nil
    }
    func cancel() { if writer?.status == .writing { writer?.cancelWriting() } }
}

@MainActor final class Recording: NSObject, @preconcurrency SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var encoder: FrameEncoder?
    private var timer: Timer?
    private var stopping = false
    private var started = Date()
    private let label = NSTextField(labelWithString: "")
    private var panel: NSPanel?
    private let done: ([CGImage]?, URL?, String?) -> Void
    let mode: RecordMode
    private let url: URL

    init(mode: RecordMode, done: @escaping ([CGImage]?, URL?, String?) -> Void) {
        self.mode = mode
        self.done = done
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + (mode == .movie ? ".mp4" : ".gif"))
    }

    func begin(_ area: CaptureArea) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == area.displayID }) else { throw ImageError.rendering }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = area.rect
        let limit: CGFloat = mode == .gif ? 800 : (mode == .movie ? 1920 : 4096)
        let scale = min(area.scale, limit / max(area.rect.width, area.rect.height))
        config.width = Int(area.rect.width * scale) / 2 * 2
        config.height = Int(area.rect.height * scale) / 2 * 2
        guard min(config.width, config.height) >= 32 else { throw ImageError.rendering }
        try await startStream(filter, config: config)
    }

    func startStream(_ filter: SCContentFilter, config: SCStreamConfiguration) async throws {
        config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(mode.fps))
        config.showsCursor = mode != .scroll
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        encoder = try FrameEncoder(mode, url: url, width: config.width, height: config.height)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
        try await stream.startCapture()
        guard !stopping else { return }
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 430, height: 52),
                            styleMask: [.nonactivatingPanel, .titled], backing: .buffered, defer: false)
        self.panel = panel
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = mode.label
        let stop = NSButton(title: L.text("完成", "Finish"), target: self, action: #selector(finish))
        let cancel = NSButton(title: L.cancel, target: self, action: #selector(cancel))
        label.textColor = .systemRed
        let row = NSStackView(views: [label, NSView(), cancel, stop])
        row.frame = CGRect(x: 12, y: 8, width: 406, height: 36)
        panel.contentView?.addSubview(row)
        if let screen = NSScreen.main {
            panel.setFrameTopLeftPoint(CGPoint(x: screen.visibleFrame.midX - 215, y: screen.visibleFrame.maxY - 8))
        }
        panel.orderFrontRegardless()
        started = Date()
        let limitSeconds = mode == .gif ? 15 : (mode == .scroll ? 120 : 600)
        label.stringValue = "● 0 s"
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let elapsed = Int(Date().timeIntervalSince(self.started))
                self.label.stringValue = "● \(elapsed) / \(limitSeconds) s  ·  \(self.encoder?.count ?? 0)"
                if elapsed >= limitSeconds { self.finish() }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !stopping, let encoder, let frames = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]], let info = frames.first,
              info[SCStreamFrameInfo.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        do { try encoder.append(sample); if encoder.full { finish() } }
        catch ImageInput.Failure.tooLarge {
            end(cancelled: false, message: L.text("達到長截圖容量上限，僅保留已擷取的部分。", "Capture limit reached. Only previously captured rows were kept."))
        }
        catch { end(cancelled: true, message: L.captureError) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in self.end(cancelled: true, message: L.captureError) }
    }
    @objc func finish() { end(cancelled: false) }
    @objc func cancel() { end(cancelled: true) }
    func end(cancelled: Bool, message: String? = nil) {
        guard !stopping else { return }
        stopping = true
        let duration = Date().timeIntervalSince(started)
        timer?.invalidate()
        panel?.orderOut(nil)
        Task {
            try? await stream?.stopCapture()
            stream = nil
            defer { try? FileManager.default.removeItem(at: url) }
            guard !cancelled, let encoder else { encoder?.cancel(); done(nil, nil, message); return }
            do {
                let image = try await encoder.finish(duration: duration)
                done(image, image == nil ? url : nil, message)
            } catch { encoder.cancel(); done(nil, nil, L.captureError) }
        }
    }
}
