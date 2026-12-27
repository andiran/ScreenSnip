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

func checkLongPages(_ source: CGImage) throws {
    var strips = Array(repeating: source, count: 325)
    let pages = try Stitch.verticalPages(&strips)
    precondition(strips.isEmpty && pages.map(\.height) == [16384, 16384, 707])
    func row(_ image: CGImage, _ y: Int) -> Data {
        pixels(image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: 1))!)
    }
    var offset = 0
    for page in pages {
        for y in [0, 1, page.height-2, page.height-1] {
            precondition(row(page, y) == row(source, (offset+y) % source.height))
        }
        offset += page.height
    }
    print("PASS: 33,475-row capture split without loss or duplicate seam rows")
    let doc = RedactionImage(pages[1])
    let rect = CGRect(x: 12, y: 16320, width: 110, height: 64)
    for effect in [Effect.mosaic, .solid, .blur] {
        let candidate = doc.snapshot()
        try candidate.apply(effect, inside: rect)
        let local = try candidate.previewDetail(around: rect)
        precondition(local.height == 112 && local.width == source.width && !doc.canUndo)
        doc.acceptEdit(candidate)
        precondition(row(local, 111) == row(doc.image, 16383))
        precondition(row(doc.image, 16383) != row(pages[1], 16383))
        precondition(row(doc.image, 16319) == row(pages[1], 16319))
        try doc.undo()
        precondition(row(doc.image, 16383) == row(pages[1], 16383))
        try doc.redo()
        try doc.undo()
    }
    print("PASS: local preview, all three redactions, undo and redo at bottom edge")
    let seam = (1_048_576 / source.width / 24) * 24
    for effect in [Effect.blur, .mosaic] {
        let reference = RedactionImage(pages[1])
        try reference.apply(effect, inside: CGRect(x: 0, y: seam-96, width: source.width, height: 192))
        try doc.apply(effect, inside: CGRect(x: 0, y: 0, width: source.width, height: 16384))
        for y in (seam-2)...(seam+2) {
            precondition(row(doc.image, y) == row(reference.image, y))
        }
        try doc.undo()
    }
    var tooMany = Array(repeating: pages[0], count: 44)
    do {
        _ = try Stitch.verticalPages(&tooMany)
        preconditionFailure("Over-budget input accepted")
    } catch ImageInput.Failure.tooLarge {}
    print("PASS: tiled blur and mosaic match reference at boundary, excessive joins refused")
}
