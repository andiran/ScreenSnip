import Dispatch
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
    private var history: [(edit: Edit, bytes: Int, marks: [Annotation], time: UInt64)] = []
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
    // A snapshot starts with its own identity. Undo and redo also replace content.
    private(set) var contentID = UUID()
    private(set) var image: CGImage { didSet { contentID = UUID() } }
    private(set) var annotations: [Annotation] = [] { didSet { contentID = UUID() } }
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

    var oldestUndo: UInt64 { history.first?.time ?? .max }
    func evictUndo() -> Int {
        guard !history.isEmpty else { return 0 }
        let bytes = history.removeFirst().bytes
        historyBytes -= bytes
        return bytes
    }

    var canUndo: Bool { !history.isEmpty }

    struct Page {
        let group: UUID
        let number: Int
        let count: Int
        let prefix: String
    }
    let page: Page?
    let isCapture: Bool
    private(set) weak var originalCapture: CGImage?

    init(_ image: CGImage, isCapture: Bool = false, byteLimit: Int = 128 * 1024 * 1024, page: Page? = nil) {
        self.page = page
        self.byteLimit = max(0, byteLimit)
        self.isCapture = isCapture
        if isCapture { originalCapture = image }
        self.image = image
    }

    // Workers own their snapshot exclusively. Pixel buffers are immutable and
    // annotations are value types. Existing undo buffers stay on the main thread.
    func snapshot() -> RedactionImage {
        let copy = RedactionImage(image, byteLimit: byteLimit, page: page)
        copy.annotations = annotations
        return copy
    }

    // Adopt one completed edit, retaining the previous undo chain if it fits.
    func acceptEdit(_ result: RedactionImage) {
        future.removeAll()
        isExported = false
        if let entry = result.history.last {
            while !history.isEmpty && (history.count >= 30 || historyBytes > byteLimit - entry.bytes) {
                _ = evictUndo()
            }
            history.append(entry)
            historyBytes += entry.bytes
        } else {
            history.removeAll()
            historyBytes = 0
        }
        image = result.image
        annotations = result.annotations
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
        history.append((edit, bytes, annotations, DispatchTime.now().uptimeNanoseconds))
        historyBytes += bytes
    }

    func canRetainPatch(_ rect: CGRect, budget: Int) -> Bool {
        let area = rect.integral
        return area.width * area.height * 4 <= CGFloat(min(byteLimit, budget))
    }

    func apply(_ effect: Effect, inside area: CGRect, color: MaskColor = .black) throws {
        // Cover every touched pixel, using the same bounds for undo and annotation clipping.
        let area = effect == .solid ? area.integral : area
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard extent.contains(area), !area.isEmpty, let original = image.cropping(to: area)
            else { throw ImageError.rendering }
        // Keep only the selected pixels for undo. Never retain a crop backed by the whole page.
        var previous: CGImage?
        if original.width * original.height * 4 <= byteLimit {
            let undo = try Self.bitmap(width: original.width, height: original.height, rowBytes: original.width * 4)
            undo.setBlendMode(.copy)
            undo.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
            guard let copy = undo.makeImage() else { throw ImageError.rendering }
            previous = copy
        }
        let output = try Self.bitmap(width: image.width, height: image.height)
        output.setBlendMode(.copy)
        output.interpolationQuality = .none
        output.draw(image, in: extent)
        let base = CGFloat(image.height) - area.maxY
        if effect == .solid {
            output.setFillColor(color.ink.color)
            output.fill(CGRect(x: area.minX, y: base, width: area.width, height: area.height))
        } else {
            // Align mosaic blocks. A 53-pixel blur needs 26 extra rows on both sides.
            let rows = max(24, (1_048_576 / original.width / 24) * 24)
            let halo = effect == .blur ? 26 : 0
            for y in stride(from: 0, to: original.height, by: rows) {
                let end = min(original.height, y + rows)
                let top = max(0, y - halo), bottom = min(original.height, end + halo)
                let band = CGRect(x: area.minX, y: area.minY + CGFloat(top),
                                  width: area.width, height: CGFloat(bottom - top))
                let patch = try filtered(effect, inside: band)
                let core = CGRect(x: 0, y: y - top, width: original.width, height: end - y)
                guard let cropped = patch.cropping(to: core) else { throw ImageError.rendering }
                output.draw(cropped, in: CGRect(x: area.minX, y: base + CGFloat(original.height - end),
                                                width: area.width, height: CGFloat(end - y)))
            }
        }
        guard let result = output.makeImage() else { throw ImageError.rendering }
        image = result
        if let previous {
            remember(.patch(effect, color, area, previous), pixels: previous)
        } else {
            history.removeAll()
            future.removeAll()
            historyBytes = 0
            isExported = false
        }
        for index in annotations.indices { annotations[index].exclude(area) }
        annotations.removeAll { area.contains($0.bounds) }
    }

    private func filtered(_ effect: Effect, inside area: CGRect) throws -> CGImage {
        guard let original = image.cropping(to: area) else { throw ImageError.rendering }
        let source = try Self.bitmap(width: original.width, height: original.height)
        source.setBlendMode(.copy)
        source.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
        // Apply effects to visible pixels, including overlapping text and drawings.
        if !annotations.isEmpty {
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
        case .solid: throw ImageError.rendering
        }
        guard let patch = destination.makeImage() else { throw ImageError.rendering }
        return patch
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

    private static func bitmap(width: Int, height: Int, rowBytes: Int = 0) throws -> CGContext {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: rowBytes, space: colorSpace,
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

    // Crop the final composited result, so filters keep their original pixel scale.
    func previewDetail(around selection: CGRect?) throws -> CGImage {
        let output = try flattened()
        guard let selection else { return output }
        let bounds = CGRect(x: 0, y: 0, width: output.width, height: output.height)
        guard bounds.contains(selection), !selection.isEmpty,
              let detail = output.cropping(to: selection.insetBy(dx: -48, dy: -48).intersection(bounds))
            else { throw ImageError.rendering }
        return detail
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
