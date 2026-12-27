import CoreGraphics
import Foundation

enum Stitch {
    // Keep single-image output when possible. For taller results, detach each
    // page before dropping its input strips so no combined giant bitmap exists.
    static let capturePixels = 96_000_000

    static func verticalPages(_ strips: inout [CGImage]) throws -> [CGImage] {
        guard let width = strips.map(\.width).max(), width <= 32_768 else { throw ImageInput.Failure.tooLarge }
        let height = strips.reduce(0) { $0 + $1.height }
        guard height <= capturePixels / width else { throw ImageInput.Failure.tooLarge }
        if height <= min(32_768, 48_000_000 / width) {
            let image = try combine(strips)
            strips.removeAll()
            return [image]
        }
        let limit = min(16_384, 24_000_000 / width)
        var result: [CGImage] = []
        var offset = 0
        strips.reverse()
        for top in stride(from: 0, to: height, by: limit) {
            let rows = min(limit, height - top)
            guard let ctx = CGContext(data: nil, width: width, height: rows, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ImageError.rendering }
            var remaining = rows
            while remaining > 0, let strip = strips.last {
                let n = min(remaining, strip.height - offset)
                guard let part = strip.cropping(to: CGRect(x: 0, y: offset, width: strip.width, height: n))
                    else { throw ImageError.rendering }
                remaining -= n
                ctx.draw(part, in: CGRect(x: 0, y: remaining, width: part.width, height: n))
                offset += n
                if offset == strip.height { strips.removeLast(); offset = 0 }
            }
            guard remaining == 0, let page = ctx.makeImage() else { throw ImageError.rendering }
            result.append(page)
        }
        return result
    }

    static func combine(_ images: [CGImage], horizontal: Bool = false) throws -> CGImage {
        guard !images.isEmpty else { throw ImageError.rendering }
        let width = horizontal ? images.reduce(0) { $0 + $1.width } : images.map(\.width).max()!
        let height = horizontal ? images.map(\.height).max()! : images.reduce(0) { $0 + $1.height }
        try ImageInput.checkSize(width: width, height: height)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ImageError.rendering }
        var x = 0, y = height
        for image in images {
            ctx.draw(image, in: CGRect(x: x, y: y - image.height, width: image.width, height: image.height))
            if horizontal { x += image.width } else { y -= image.height }
        }
        guard let result = ctx.makeImage() else { throw ImageError.rendering }
        return result
    }
}

// Match horizontal scan lines in successive frames. Reject ambiguous blank regions.
struct ScrollSequence {
    private(set) var strips: [CGImage] = []
    private var previous: [UInt8] = []
    private let samples = 64
    private var total = 0

    mutating func finish() throws -> [CGImage] {
        try Stitch.verticalPages(&strips)
    }

    mutating func append(_ image: CGImage) throws {
        let h = image.height
        guard h >= 32, let ctx = CGContext(data: nil, width: samples, height: h, bitsPerComponent: 8,
            bytesPerRow: samples, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
              let data = ctx.data else { throw ImageError.rendering }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: samples, height: h))
        let rows = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: samples * h))
        var added = h
        if !previous.isEmpty {
            guard rows.count == previous.count, strips.first?.width == image.width else { throw ImageError.rendering }
            if rows == previous { return }
            var best = 6.0
            added = 0
            for shift in 0...(h * 3 / 4) {
                var error = 0, count = 0, low = 255, high = 0
                let overlap = h - shift
                for y in stride(from: 0, to: overlap, by: max(1, overlap / 48)) {
                    for x in stride(from: 2, to: samples - 3, by: 2) {
                        let pixel = Int(rows[y * samples + x])
                        error += abs(pixel - Int(previous[(y + shift) * samples + x]))
                        low = min(low, pixel)
                        high = max(high, pixel)
                        count += 1
                    }
                }
                let score = Double(error) / Double(count)
                if high - low > 18 && score < best {
                    best = score
                    added = shift
                    if score == 0 { break }
                }
            }
        }
        guard added > 0 else { return }
        guard total + added <= min(131_072, Stitch.capturePixels / image.width)
            else { throw ImageInput.Failure.tooLarge }
        guard let strip = image.cropping(to: CGRect(x: 0, y: h - added, width: image.width, height: added)) else { throw ImageError.rendering }
        // Detach the strip so a small contribution doesn't retain the entire captured frame.
        strips.append(try Stitch.combine([strip]))
        total += added
        previous = rows
    }
}
