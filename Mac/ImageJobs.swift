import AppKit

// Limit simultaneous full-resolution allocations. Deliver results even while an
// AppKit preview is running its own nested event loop.
enum ImageJobs {
    private static let queue = DispatchQueue(label: "ScreenSnip.images", qos: .userInitiated)

    @MainActor @discardableResult
    static func run<T>(_ work: @escaping () throws -> T,
                       completion: @escaping @MainActor (Result<T, Error>) -> Void) -> DispatchWorkItem {
        let job = DispatchWorkItem {
            let result = autoreleasepool { Result { try work() } }
            let modes = [RunLoop.Mode.default.rawValue, RunLoop.Mode.modalPanel.rawValue] as CFArray
            CFRunLoopPerformBlock(CFRunLoopGetMain(), modes) {
                MainActor.assumeIsolated { completion(result) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        queue.async(execute: job)
        return job
    }
}

enum PageExport {
    static func prefix(at date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd_HHmmss"
        return "ScreenSnip_" + format.string(from: date)
    }

    static func name(_ page: RedactionImage.Page) -> String {
        page.prefix + String(format: "_%02d.png", page.number)
    }

    // Write each page separately. Exclusive creation also handles concurrent
    // saves to the same directory without overwriting an existing file.
    static func write(_ image: RedactionImage, in folder: URL) throws -> URL {
        guard let page = image.page else { throw ImageError.encoding }
        let data = try image.pngData()
        let base = folder.appendingPathComponent(name(page)).deletingPathExtension()
        for suffix in 0..<10000 {
            let file = suffix == 0 ? base : folder.appendingPathComponent(base.lastPathComponent + "_\(suffix)")
            let url = file.appendingPathExtension("png")
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    static func batch(_ images: [RedactionImage], in folder: URL) -> [Result<URL, Error>] {
        images.map { image in autoreleasepool { Result { try write(image, in: folder) } } }
    }
}
