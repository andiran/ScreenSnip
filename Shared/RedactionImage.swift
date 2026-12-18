import CoreGraphics
import Foundation
import Accelerate
import ImageIO
import UniformTypeIdentifiers

enum Effect: Int {
    case mosaic, blur, solid
}

enum ImageError: Error {
    case rendering, encoding
}

final class RedactionImage {
    private enum Edit {
        case patch(CGRect, CGImage)
        case crop(CGImage)
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var history: [(edit: Edit, bytes: Int)] = []
    private let byteLimit: Int
    private(set) var historyBytes = 0
    private(set) var isExported = false
    func markExported() { isExported = true }
    func needsConfirmation(clearing: Bool) -> Bool { clearing && !isExported }
    private(set) var image: CGImage
    var canUndo: Bool { !history.isEmpty }

    init(_ image: CGImage, byteLimit: Int = 128 * 1024 * 1024) {
        self.byteLimit = max(0, byteLimit)
        self.image = image
    }

    private func remember(_ edit: Edit, pixels: CGImage) {
        isExported = false
        let bytes = pixels.bytesPerRow * pixels.height
        // An unrecordable edit breaks the undo chain. Never replay older patches across it.
        while !history.isEmpty && (history.count >= 30 || historyBytes > byteLimit - bytes) {
            historyBytes -= history.removeFirst().bytes
        }
        guard bytes <= byteLimit else { return }
        history.append((edit, bytes))
        historyBytes += bytes
    }

    func apply(_ effect: Effect, inside area: CGRect) throws {
        guard let original = image.cropping(to: area) else { throw ImageError.rendering }
        let source = try Self.bitmap(width: original.width, height: original.height)
        source.setBlendMode(.copy)
        source.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))

        let destination = try Self.bitmap(width: source.width, height: source.height)
        switch effect {
        case .mosaic:
            try Self.pixelate(source, into: destination)
        case .blur:
            var input = Self.buffer(for: source)
            var output = Self.buffer(for: destination)
            let result = vImageTentConvolve_ARGB8888(
                &input, &output, nil, 0, 0, 53, 53, nil, vImage_Flags(kvImageEdgeExtend)
            )
            guard result == kvImageNoError else { throw ImageError.rendering }
        case .solid:
            destination.setBlendMode(.copy)
            destination.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            destination.fill(CGRect(x: 0, y: 0, width: destination.width, height: destination.height))
        }

        guard let patch = destination.makeImage(), let previous = source.makeImage() else {
            throw ImageError.rendering
        }
        try replace(area, with: patch)
        remember(.patch(area, previous), pixels: previous)
    }

    func crop(to area: CGRect) throws {
        guard !area.isEmpty, let cropped = image.cropping(to: area) else {
            throw ImageError.rendering
        }
        // Detach the crop so it cannot pin a larger backing store after eviction.
        let bitmap = try Self.bitmap(width: cropped.width, height: cropped.height)
        bitmap.setBlendMode(.copy)
        bitmap.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        guard let detached = bitmap.makeImage() else { throw ImageError.rendering }
        remember(.crop(image), pixels: image)
        image = detached
    }

    func undo() throws {
        guard let edit = history.last else { return }
        switch edit.edit {
        case let .patch(area, previous):
            try replace(area, with: previous)
        case let .crop(previous):
            image = previous
        }
        historyBytes -= history.removeLast().bytes
        isExported = false
    }

    private func replace(_ area: CGRect, with patch: CGImage) throws {
        let context = try Self.bitmap(width: image.width, height: image.height)
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        // CGImage cropping uses a top-left origin, while CGContext drawing uses a bottom-left origin.
        let destination = CGRect(x: area.minX, y: CGFloat(image.height) - area.maxY,
                                 width: area.width, height: area.height)
        context.draw(patch, in: destination)
        guard let updated = context.makeImage() else { throw ImageError.rendering }
        image = updated
    }

    private static func bitmap(width: Int, height: Int) throws -> CGContext {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ImageError.rendering }
        return context
    }

    private static func buffer(for context: CGContext) -> vImage_Buffer {
        vImage_Buffer(data: context.data, height: vImagePixelCount(context.height),
                      width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)
    }

    private static func pixelate(_ source: CGContext, into destination: CGContext) throws {
        guard let sourceData = source.data, let destinationData = destination.data else {
            throw ImageError.rendering
        }
        let pixels = sourceData.assumingMemoryBound(to: UInt8.self)
        let output = destinationData.assumingMemoryBound(to: UInt8.self)
        let blockSize = 24
        for top in stride(from: 0, to: source.height, by: blockSize) {
            let bottom = min(top + blockSize, source.height)
            for left in stride(from: 0, to: source.width, by: blockSize) {
                let right = min(left + blockSize, source.width)
                var totals = SIMD4<Int>.zero
                for y in top..<bottom {
                    for x in left..<right {
                        let offset = y * source.bytesPerRow + x * 4
                        totals &+= SIMD4(Int(pixels[offset]), Int(pixels[offset + 1]),
                                        Int(pixels[offset + 2]), Int(pixels[offset + 3]))
                    }
                }
                let count = (bottom - top) * (right - left)
                let average = SIMD4<UInt8>(truncatingIfNeeded: totals / SIMD4(repeating: count))
                for y in top..<bottom {
                    for x in left..<right {
                        let offset = y * destination.bytesPerRow + x * 4
                        output[offset] = average[0]
                        output[offset + 1] = average[1]
                        output[offset + 2] = average[2]
                        output[offset + 3] = average[3]
                    }
                }
            }
        }
    }

    func pngData() throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { throw ImageError.encoding }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.encoding }
        return data as Data
    }
}
