import AVFoundation
import ImageIO
import AppKit

func checkStitching(_ source: CGImage) throws {
    let a = source.cropping(to: CGRect(x: 0, y: 0, width: source.width, height: 70))!
    let b = source.cropping(to: CGRect(x: 0, y: 33, width: source.width, height: 70))!
    var seq = ScrollSequence()
    try seq.append(a)
    try seq.append(a)
    try seq.append(b)
    let combined = try Stitch.combine(seq.strips)
    precondition(combined.height == source.height && pixels(combined) == pixels(source))
    let wide = try Stitch.combine([a, b], horizontal: true)
    precondition(wide.width == source.width * 2 && wide.height == 70)
    print("PASS: duplicate frames, overlap detection, exact vertical reconstruction and horizontal joining")
}

func syntheticSample(_ frame: Int) -> CMSampleBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
    let pixel = buffer!
    CVPixelBufferLockBaseAddress(pixel, [])
    let base = CVPixelBufferGetBaseAddress(pixel)!
    for y in 0..<180 {
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(pixel)).assumingMemoryBound(to: UInt32.self)
        for x in 0..<320 { row[x] = x < 50 + frame * 30 ? 0xff00ff00 : 0xff0000ff }
    }
    CVPixelBufferUnlockBaseAddress(pixel, [])
    var desc: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel, formatDescriptionOut: &desc)
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 8),
                                    presentationTimeStamp: CMTime(value: Int64(frame), timescale: 8), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel, formatDescription: desc!,
                                            sampleTiming: &timing, sampleBufferOut: &sample)
    return sample!
}

@MainActor func checkRecording() {
    var finished = false
    Task {
        do {
            for mode in [RecordMode.gif, .movie] {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + (mode == .gif ? ".gif" : ".mp4"))
                defer { try? FileManager.default.removeItem(at: url) }
                let encoder = try FrameEncoder(mode, url: url, width: 320, height: 180)
                for frame in 0..<6 {
                    try encoder.append(syntheticSample(frame))
                    try await Task.sleep(for: .milliseconds(40))
                }
                _ = try await encoder.finish(duration: 0.75)
                if mode == .gif {
                    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
                    precondition(CGImageSourceGetCount(source) == 6)
                } else {
                    let asset = AVURLAsset(url: url)
                    let video = try await asset.loadTracks(withMediaType: .video)
                    let audio = try await asset.loadTracks(withMediaType: .audio)
                    let duration = try await asset.load(.duration)
                    precondition(video.count == 1 && audio.isEmpty && duration.seconds >= 0.7)
                }
            }
            finished = true
        } catch { fatalError("Encoder test failed: \(error)") }
    }
    let deadline = Date().addingTimeInterval(30)
    while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    precondition(finished)
    print("PASS: synthetic six-frame GIF and silent H.264 MP4 tracks and duration")
}
