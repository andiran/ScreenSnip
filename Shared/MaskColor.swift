import Foundation
import CoreGraphics

struct MaskColor: Equatable {
    let rgb: Int
    static let black = MaskColor(0)
    static let palette = [0x000000, 0xffffff, 0x808080, 0xff3b30, 0xffcc00, 0x34c759, 0x007aff].map { MaskColor($0) }

    init(_ value: Int) { rgb = (0...0xffffff).contains(value) ? value : 0 }

    init(ink: Ink) {
        func byte(_ value: CGFloat) -> Int { Int((max(0, min(1, value)) * 255).rounded()) }
        self.init(byte(ink.red) << 16 | byte(ink.green) << 8 | byte(ink.blue))
    }

    var ink: Ink {
        Ink(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, width: 4)
    }
    var hex: String { String(format: "#%06X", rgb) }
    func save(_ defaults: UserDefaults = .standard) { defaults.set(rgb, forKey: "redactionRGB") }
    static func load(_ defaults: UserDefaults = .standard) -> Self { Self(defaults.integer(forKey: "redactionRGB")) }

    static func sample(_ image: CGImage, at point: CGPoint) throws -> Self {
        let rect = CGRect(x: floor(point.x), y: floor(point.y), width: 1, height: 1)
        guard let pixel = image.cropping(to: rect),
              let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = ctx.data else { throw ImageError.rendering }
        ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let alpha = Int(bytes[3])
        guard alpha > 0 else { throw ImageError.rendering }
        func channel(_ i: Int) -> Int { min(255, (Int(bytes[i]) * 255 + alpha / 2) / alpha) }
        return Self(channel(0) << 16 | channel(1) << 8 | channel(2))
    }
}
