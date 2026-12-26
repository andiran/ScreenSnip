import Foundation
import CoreGraphics

// An opt-in baseline, not a timing assertion. Repeat on the same hardware for comparisons.
func runBenchmarks() throws {
    for (width, height) in [(3840, 2160), (5120, 2880), (6016, 3384)] {
        try autoreleasepool {
            guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ImageError.rendering }
            for y in 0..<height {
                bitmap.setFillColor(red: CGFloat(y % 256) / 255, green: 0.5, blue: 0.6, alpha: 1)
                bitmap.fill(CGRect(x: 0, y: y, width: width, height: 1))
            }
            guard let image = bitmap.makeImage() else { throw ImageError.rendering }
            let doc = RedactionImage(image)
            let rect = CGRect(x: 10, y: 10, width: 640, height: 240)
            func median(_ block: () throws -> Void) rethrows -> String {
                let times = try (0..<3).map { _ -> Double in
                    let start = DispatchTime.now().uptimeNanoseconds
                    try autoreleasepool(invoking: block)
                    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                }
                return String(format: "%.1f", times.sorted()[1])
            }
            let solid = try median { try doc.apply(.solid, inside: rect) }
            let blur = try median { try doc.apply(.blur, inside: rect.offsetBy(dx: 700, dy: 0)) }
            let png = try median { _ = try doc.pngData() }
            print("BENCH \(width)x\(height) median ms: solid \(solid), blur \(blur), PNG \(png)")
        }
    }
}
