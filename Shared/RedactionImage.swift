import CoreGraphics
import Foundation
import Accelerate
import ImageIO
import UniformTypeIdentifiers

enum Effect {
    case mosaic, blur, solid
}

enum ImageError: Error {
    case rendering, encoding
}

final class RedactionImage {
    private enum Edit {
        case patch(Effect, MaskColor, CGRect, CGImage)
        case batch(MaskColor, [CGRect], CGImage)
        case crop(CGRect, CGImage)
        case annotations
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var history: [(edit: Edit, bytes: Int, marks: [Annotation])] = []
    // Replay deterministic operations. Redo never retains another pixel buffer.
    private enum Command {
        case patch(Effect, MaskColor, CGRect)
        case batch(MaskColor, [CGRect])
        case crop(CGRect)
        case annotations([Annotation])
    }
    private var future: [Command] = []
    var canRedo: Bool { !future.isEmpty }
    private let byteLimit: Int
    private(set) var historyBytes = 0
    private(set) var isExported = false
    func markExported() { isExported = true }
    func needsConfirmation(clearing: Bool) -> Bool { clearing && !isExported }
    private(set) var image: CGImage
    private(set) var annotations: [Annotation] = []
    var nextNumber: Int {
        (annotations.compactMap { $0.kind == .number ? Int($0.text) : nil }.max() ?? 0) + 1
    }

    func put(_ mark: Annotation) {
        var updated = annotations
        if let index = updated.firstIndex(where: { $0.id == mark.id }) {
            updated[index] = mark
        } else {
            updated.append(mark)
        }
        setAnnotations(updated)
    }

    func remove(_ id: UUID) {
        setAnnotations(annotations.filter { $0.id != id })
    }

    private func setAnnotations(_ updated: [Annotation]) {
        guard annotations != updated else { return }
        remember(.annotations)
        annotations = updated
    }

    var canUndo: Bool { !history.isEmpty }

    let isCapture: Bool
    private(set) weak var originalCapture: CGImage?

    init(_ image: CGImage, isCapture: Bool = false, byteLimit: Int = 128 * 1024 * 1024) {
        self.byteLimit = max(0, byteLimit)
        self.isCapture = isCapture
        if isCapture { originalCapture = image }
        self.image = image
    }

    private func remember(_ edit: Edit, pixels: CGImage? = nil) {
        future.removeAll()
        isExported = false
        let bytes = pixels.map { $0.bytesPerRow * $0.height } ?? 0
        // An unrecordable edit breaks the undo chain. Never replay older patches across it.
        while !history.isEmpty && (history.count >= 30 || historyBytes > byteLimit - bytes) {
            historyBytes -= history.removeFirst().bytes
        }
        guard bytes <= byteLimit else { return }
        history.append((edit, bytes, annotations))
        historyBytes += bytes
    }

    func apply(_ effect: Effect, inside area: CGRect, color: MaskColor = .black) throws {
        guard let original = image.cropping(to: area) else { throw ImageError.rendering }
        let source = try Self.bitmap(width: original.width, height: original.height)
        source.setBlendMode(.copy)
        source.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))

        guard let previous = source.makeImage() else { throw ImageError.rendering }
        // Apply effects to visible pixels, including overlapping text and drawings.
        if effect != .solid && !annotations.isEmpty {
            drawAnnotations(in: source, offset: area.origin)
        }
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
            destination.setFillColor(color.ink.color)
            destination.fill(CGRect(x: 0, y: 0, width: destination.width, height: destination.height))
        }

        guard let patch = destination.makeImage() else {
            throw ImageError.rendering
        }
        try replace(area, with: patch)
        remember(.patch(effect, color, area, previous), pixels: previous)
        for index in annotations.indices { annotations[index].exclude(area) }
        annotations.removeAll { area.contains($0.bounds) }
    }

    func redact(_ regions: [CGRect], color: MaskColor = .black) throws {
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let areas = regions.map { $0.integral.intersection(extent) }.filter { !$0.isEmpty }
        guard !areas.isEmpty else { return }
        let bitmap = try Self.bitmap(width: image.width, height: image.height)
        bitmap.setBlendMode(.copy)
        bitmap.draw(image, in: extent)
        bitmap.setFillColor(color.ink.color)
        for rect in areas {
            bitmap.fill(CGRect(x: rect.minX, y: extent.height - rect.maxY, width: rect.width, height: rect.height))
        }
        guard let output = bitmap.makeImage() else { throw ImageError.rendering }
        remember(.batch(color, areas, image), pixels: image)
        image = output
        for area in areas {
            for index in annotations.indices { annotations[index].exclude(area) }
            annotations.removeAll { area.contains($0.bounds) }
        }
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
        remember(.crop(area, image), pixels: image)
        annotations = annotations.compactMap { $0.cropped(to: area) }
        image = detached
    }

    func undo() throws {
        guard let edit = history.last else { return }
        switch edit.edit {
        case let .patch(effect, color, area, previous):
            try replace(area, with: previous)
            future.append(.patch(effect, color, area))
        case let .batch(color, areas, previous):
            future.append(.batch(color, areas))
            image = previous
        case let .crop(area, previous):
            future.append(.crop(area))
            image = previous
        case .annotations:
            future.append(.annotations(annotations))
        }
        annotations = edit.marks
        historyBytes -= history.removeLast().bytes
        isExported = false
    }

    func redo() throws {
        guard let command = future.last else { return }
        // A successful edit invalidates future. Restore only the unplayed tail.
        let remaining = future.dropLast()
        switch command {
        case let .patch(effect, color, area): try apply(effect, inside: area, color: color)
        case let .batch(color, areas): try redact(areas, color: color)
        case let .crop(area): try crop(to: area)
        case let .annotations(marks): setAnnotations(marks)
        }
        future = Array(remaining)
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

    private func drawAnnotations(in context: CGContext, offset: CGPoint) {
        context.saveGState()
        context.setBlendMode(.normal)
        context.translateBy(x: -offset.x, y: CGFloat(context.height) + offset.y)
        context.scaleBy(x: 1, y: -1)
        for mark in annotations { mark.draw(in: context) }
        context.restoreGState()
    }

    func flattened() throws -> CGImage {
        guard !annotations.isEmpty else { return image }
        let context = try Self.bitmap(width: image.width, height: image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        drawAnnotations(in: context, offset: .zero)
        guard let result = context.makeImage() else { throw ImageError.rendering }
        return result
    }

    func pngData() throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { throw ImageError.encoding }
        CGImageDestinationAddImage(destination, try flattened(), nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.encoding }
        return data as Data
    }
}
