import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageInput {
    case file(URL)
    case data(Data)

    enum Failure: Error { case unreadable, tooLarge }
    static let types: [UTType] = [.png, .jpeg, .heic, .heif, .tiff]

    static func checkSize(width: Int, height: Int) throws {
        guard width > 0, height > 0 else { throw Failure.unreadable }
        guard max(width, height) <= 32_768, width <= 48_000_000 / height else {
            throw Failure.tooLarge
        }
    }

    func decode() throws -> CGImage {
        let source: CGImageSource?
        switch self {
        case let .file(url):
            guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw Failure.unreadable }
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        case let .data(data):
            source = CGImageSourceCreateWithData(data as CFData, nil)
        }
        guard let source, let type = CGImageSourceGetType(source),
              Self.types.contains(where: { $0.identifier == type as String }),
              CGImageSourceGetCount(source) > 0 else { throw Failure.unreadable }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let metadata = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = metadata[kCGImagePropertyPixelWidth] as? Int,
              let height = metadata[kCGImagePropertyPixelHeight] as? Int else { throw Failure.unreadable }
        try Self.checkSize(width: width, height: height)

        // Request full resolution with EXIF orientation, never an embedded preview.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else { throw Failure.unreadable }
        try Self.checkSize(width: image.width, height: image.height)
        // Detach pixels from the file, color profile and original metadata before export.
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.unreadable }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let result = context.makeImage() else { throw Failure.unreadable }
        return result
    }
}
