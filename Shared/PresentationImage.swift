import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct PresentationImage {
    enum Format: String, CaseIterable {
        case png = "PNG", jpeg = "JPEG", tiff = "TIFF"
        var type: UTType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            case .tiff: return .tiff
            }
        }
    }
    enum Background: Int, CaseIterable {
        case clear, white, black, ocean, sunset, violet
        var colors: [Int] {
            switch self {
            case .clear: return []
            case .white: return [0xffffff]
            case .black: return [0x161920]
            case .ocean: return [0x163b83, 0x37dac7]
            case .sunset: return [0xffbc72, 0xd64273]
            case .violet: return [0x403d95, 0xc69bff]
            }
        }
    }
    var format = Format.png
    var background = Background.clear
    var width: Int
    var padding = 0
    var radius = 0
    var shadow = false
    var quality = 0.9

    func dimensions(_ source: CGImage) throws -> CGSize {
        guard (1...32768).contains(width), (0...512).contains(padding), radius >= 0 else { throw ImageError.rendering }
        let height = max(1, Int((Double(width) * Double(source.height) / Double(source.width)).rounded()))
        let w = width + 2 * padding, h = height + 2 * padding
        try ImageInput.checkSize(width: w, height: h)
        return CGSize(width: w, height: h)
    }

    func render(_ image: CGImage, preview: Bool = false) throws -> CGImage {
        let size = try dimensions(image)
        let scale = preview ? min(1, 900 / size.width, 500 / size.height) : 1
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: max(1, Int((size.width * scale).rounded())),
                                  height: max(1, Int((size.height * scale).rounded())), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ImageError.rendering }
        ctx.scaleBy(x: CGFloat(ctx.width) / size.width, y: CGFloat(ctx.height) / size.height)
        let bounds = CGRect(origin: .zero, size: size)
        let colors = (background == .clear && format == .jpeg ? Background.white : background).colors.map {
            CGColor(srgbRed: CGFloat($0 >> 16) / 255, green: CGFloat(($0 >> 8) & 255) / 255,
                    blue: CGFloat($0 & 255) / 255, alpha: 1)
        }
        if colors.count == 1 {
            ctx.setFillColor(colors[0])
            ctx.fill(bounds)
        } else if colors.count > 1, let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        }
        let rect = bounds.insetBy(dx: CGFloat(padding), dy: CGFloat(padding))
        let corner = min(CGFloat(radius), rect.width / 2, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        if shadow && padding > 0 {
            ctx.saveGState()
            let outside = CGMutablePath()
            outside.addRect(bounds)
            outside.addPath(path)
            ctx.addPath(outside)
            ctx.clip(using: .evenOdd)
            ctx.setShadow(offset: CGSize(width: 0, height: -CGFloat(padding) * 0.18),
                          blur: CGFloat(padding) * scale * 0.55, color: CGColor(gray: 0, alpha: 0.45))
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        guard let output = ctx.makeImage() else { throw ImageError.rendering }
        return output
    }

    func encode(_ rendered: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(bytes, format.type.identifier as CFString, 1, nil)
        else { throw ImageError.encoding }
        let options: [CFString: Any] = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: quality] : [:]
        CGImageDestinationAddImage(writer, rendered, options as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw ImageError.encoding }
        return bytes as Data
    }
}

final class CaptureHistory {
    private(set) var images: [CGImage] = []
    private(set) var enabled = false
    func enable(_ value: Bool) {
        enabled = value
        if !value { clear() }
    }
    func clear() { images.removeAll() }
    func forget(_ document: RedactionImage) {
        if let original = document.originalCapture {
            images.removeAll { $0 === original }
        }
    }
    func record(_ image: CGImage) {
        guard enabled, image.bytesPerRow * image.height <= 128 * 1024 * 1024 else { return }
        images.insert(image, at: 0)
        while images.count > 10 || images.reduce(0, { $0 + $1.bytesPerRow * $1.height }) > 128 * 1024 * 1024 {
            images.removeLast()
        }
    }
}
