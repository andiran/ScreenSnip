import CoreGraphics
import Foundation

// The small grayscale image is only a layout probe. Vision always gets original pixels.
struct DenseText {
    struct Tile {
        let crop: CGRect
        let core: Range<Int>

        func owns(_ y: CGFloat, margin: CGFloat) -> Bool {
            y >= CGFloat(core.lowerBound) - margin && y < CGFloat(core.upperBound) + margin
        }

        // Every alternative still covers the core. Page edges stay fixed.
        func alternatives(height: Int) -> [CGRect] {
            [24, -8, 40].map { shift in
                let top = core.lowerBound == 0 ? 0 : max(0, crop.minY + shift)
                let bottom = core.upperBound == height ? crop.maxY : min(CGFloat(height), crop.maxY + shift)
                return CGRect(x: crop.minX, y: top, width: crop.width, height: bottom - top)
            }
        }
    }

    static func tiles(_ image: CGImage) -> [Tile] {
        let w = image.width, h = image.height
        guard h >= 4096, w * h >= 8_000_000 else { return [] }
        // Keep small strokes visible in the probe of a wide page.
        let width = w > 4096 ? min(3072, w / 4) : min(1024, w / 4), height = min(4096, h / 4)
        guard width >= 32, let ctx = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue), let data = ctx.data else { return [] }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pointer = data.assumingMemoryBound(to: UInt8.self)

        // Count separated horizontal bands of short, high-contrast strokes.
        // Blank pages, sparse titles and continuous texture should not trigger a retry.
        func measure(_ columns: Range<Int>) -> (left: Int, right: Int, bands: Int) {
            var left = width, right = 0, bands = 0, run = 0
            for y in 0..<height {
                let row = pointer.advanced(by: y * ctx.bytesPerRow)
                var first = width, last = 0, edges = 0
                for x in max(1, columns.lowerBound)..<columns.upperBound where abs(Int(row[x]) - Int(row[x-1])) >= 36 {
                    first = min(first, x)
                    last = x
                    edges += 1
                }
                if edges >= 10 {
                    run += 1
                    left = min(left, first)
                    right = max(right, last)
                } else {
                    if run >= 2 && run <= 12 { bands += 1 }
                    run = 0
                }
            }
            return (left, right, bands)
        }
        let threshold = max(32, h / 140)
        let (left, right, bands) = measure(0..<width)
        guard right > left else { return [] }

        // Bound both the area per request and the number of serial retries.
        let x = max(0, left * w / width - 96)
        let end = min(w, ((right * w / width + 96 - x + 255) / 256) * 256 + x)
        let span = end - x
        if span <= 2560 {
            guard bands >= threshold else { return [] }
            let step = min(1536, 4_000_000 / span - 160)
            guard h <= step * 16 else { return [] }
            return rows(h, step: step, strips: [x..<end])
        }

        // Too wide for one region. Neighbouring strips share 640 px so that a value cut by
        // one is whole in the other, unless a blank gutter gives a clean place to split.
        let shared = 640
        let count = (span - shared + 2560 - shared - 1) / (2560 - shared)
        let size = (span + shared * (count - 1) + count - 1) / count
        var strips = (0..<count).map { i in
            let start = x + i * (size - shared)
            return start..<min(end, start + size)
        }
        // Staggered columns can hide every blank row, so also look through narrow windows.
        guard bands >= threshold || stride(from: x, to: end, by: 320).contains(where: {
            measure($0 * width / w..<min(end, $0 + 640) * width / w).bands >= threshold
        }) else { return [] }
        for i in 1..<count {
            let zone = strips[i].lowerBound * width / w + 1..<strips[i-1].upperBound * width / w
            var best = 0..<0, start = zone.lowerBound
            for column in zone.lowerBound...zone.upperBound {
                let blank = column < zone.upperBound && (0..<height).allSatisfy {
                    let row = pointer.advanced(by: $0 * ctx.bytesPerRow)
                    return abs(Int(row[column]) - Int(row[column-1])) < 8
                }
                if blank { continue }
                if column - start > best.count { best = start..<column }
                start = column + 1
            }
            guard best.count * w / width >= 64 else { continue }
            let cut = (best.lowerBound + best.upperBound) * w / width / 2
            strips[i-1] = strips[i-1].lowerBound..<cut
            strips[i] = cut..<strips[i].upperBound
        }
        // Enough for every supported image of at most 48 MP.
        let step = min(1536, 4_000_000 / size - 160)
        guard (h + step - 1) / step * count <= 28 else { return [] }
        return rows(h, step: step, strips: strips)
    }

    private static func rows(_ h: Int, step: Int, strips: [Range<Int>]) -> [Tile] {
        stride(from: 0, to: h, by: step).flatMap { y in
            let top = max(0, y - 80), bottom = min(h, y + step + 80)
            return strips.map {
                Tile(crop: CGRect(x: $0.lowerBound, y: top, width: $0.count, height: bottom-top), core: y..<min(h, y + step))
            }
        }
    }
}
