import AppKit
import CoreGraphics
import Foundation
import ImageIO

if CommandLine.arguments.contains("--large-vision") {
    try MainActor.assumeIsolated { try checkLargeVision(detect: CommandLine.arguments.contains("--smart")) }
    exit(0)
}
if CommandLine.arguments.contains("--layout-vision") {
    try MainActor.assumeIsolated { try checkLayoutVision(detect: CommandLine.arguments.contains("--smart")) }
    exit(0)
}

let width = 137
let height = 103
let area = CGRect(x: 13, y: 8, width: 71, height: 39)
let overlap = CGRect(x: 48, y: 24, width: 75, height: 62)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let alpha = CGImageAlphaInfo.premultipliedLast.rawValue
var pattern = Data()
for y in 0..<height {
    for x in 0..<width {
        pattern.append(contentsOf: [UInt8((x * 37 + y * 11) % 256),
                                    UInt8((x * 17 + y * 23) % 256),
                                    UInt8((x * 9 + y * 37) % 256), 255])
    }
}
let source = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                     bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: alpha),
                     provider: CGDataProvider(data: pattern as CFData)!, decode: nil,
                     shouldInterpolate: false, intent: .defaultIntent)!

func pixels(_ image: CGImage) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: colorSpace, bitmapInfo: alpha)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return Data(bytes: context.data!, count: width * height * 4)
}

func verifyChange(from before: Data, to after: Data, within target: CGRect) {
    var changes = 0
    for y in 0..<height {
        for x in 0..<width {
            let offset = (y * width + x) * 4
            if before[offset..<(offset + 4)] != after[offset..<(offset + 4)] {
                precondition(target.contains(CGPoint(x: x, y: y)), "Modified a pixel outside selection: \(x), \(y)")
                changes += 1
            }
        }
    }
    precondition(changes > Int(target.width * target.height) / 2, "Effect was not applied")
}

// A fractional selection touching the bottom right must leave no blended edge pixels.
do {
    let doc = RedactionImage(source)
    let rect = CGRect(x: 130.75, y: 99.5, width: 6.25, height: 3.5)
    precondition(!doc.canRetainPatch(rect, budget: 111) && doc.canRetainPatch(rect, budget: 112))
    try doc.apply(.solid, inside: rect)
    let result = pixels(doc.image)
    verifyChange(from: pattern, to: result, within: rect.integral)
    for y in 99..<height {
        for x in 130..<width {
            let i = (y * width + x) * 4
            precondition(Array(result[i..<i+4]) == [0, 0, 0, 255])
        }
    }
    try doc.undo()
    precondition(pixels(doc.image) == pattern)
    try doc.redo()
    precondition(pixels(doc.image) == result)
    print("PASS: fractional solid mask covers edge pixels, undo and redo match")
}

let document = RedactionImage(source)
try document.apply(.mosaic, inside: area)
let mosaic = pixels(document.image)
verifyChange(from: pattern, to: mosaic, within: area)
try document.apply(.blur, inside: overlap)
let blurred = pixels(document.image)
verifyChange(from: mosaic, to: blurred, within: overlap)
let png = try document.pngData()
let saved = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil)!
precondition(pixels(saved) == blurred)
try document.undo()
precondition(pixels(document.image) == mosaic)
try document.undo()
precondition(pixels(document.image) == pattern && !document.canUndo)
try document.apply(.mosaic, inside: CGRect(x: width - 1, y: height - 1, width: 1, height: 1))
let edgePNG = try document.pngData()
precondition(!edgePNG.isEmpty)
try document.undo()
precondition(pixels(document.image) == pattern)
print("PASS: mosaic and blur change only selected pixels, overlap undo restores the prior image, and PNG preserves edited pixels.")
let small = CGRect(x: 4, y: 78, width: 7, height: 4)
try document.apply(.blur, inside: small)
verifyChange(from: pattern, to: pixels(document.image), within: small)
print("PASS: blur handles selections smaller than its kernel.")

func verifySolidPNG(_ document: RedactionImage, before: Data, inside target: CGRect) throws {
    let encoded = try document.pngData()
    let pngSource = CGImageSourceCreateWithData(encoded as CFData, nil)!
    precondition(CGImageSourceGetCount(pngSource) == 1)
    let decoded = CGImageSourceCreateImageAtIndex(pngSource, 0, nil)!
    precondition(decoded.width == width && decoded.height == height)
    let exported = pixels(decoded)
    let opaqueBlack: [UInt8] = [0, 0, 0, 255]
    for y in 0..<height {
        for x in 0..<width {
            let offset = (y * width + x) * 4
            let channels = offset..<(offset + 4)
            if target.contains(CGPoint(x: x, y: y)) {
                precondition(exported[channels].elementsEqual(opaqueBlack),
                             "Exported selection pixel is not opaque black at \(x), \(y)")
            } else {
                precondition(exported[channels] == before[channels],
                             "Exported image changed outside selection at \(x), \(y)")
            }
        }
    }
}

let beforeSolid = pixels(document.image)
let intersecting = CGRect(x: 5, y: 79, width: 12, height: 8)
try document.apply(.solid, inside: intersecting)
try verifySolidPNG(document, before: beforeSolid, inside: intersecting)
try document.undo()
precondition(pixels(document.image) == beforeSolid)

let transparent = Data(repeating: 0, count: width * height * 4)
let transparentSource = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                 bytesPerRow: width * 4, space: colorSpace,
                                 bitmapInfo: CGBitmapInfo(rawValue: alpha),
                                 provider: CGDataProvider(data: transparent as CFData)!, decode: nil,
                                 shouldInterpolate: false, intent: .defaultIntent)!
let transparentDocument = RedactionImage(transparentSource)
let edgeSelection = CGRect(x: width - 1, y: height - 1, width: 1, height: 1)
try transparentDocument.apply(.solid, inside: edgeSelection)
try verifySolidPNG(transparentDocument, before: transparent, inside: edgeSelection)
try transparentDocument.undo()
precondition(pixels(transparentDocument.image) == transparent)

print("PASS: PNG stores opaque black throughout the solid selection, including transparent edge pixels; other pixels and undo are preserved.")

let cropDocument = RedactionImage(source)
try cropDocument.apply(.solid, inside: area)
let beforeCrop = pixels(cropDocument.image)
try cropDocument.crop(to: overlap)
let exportedCrop = try cropDocument.pngData()
let cropPNG = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(exportedCrop as CFData, nil)!, 0, nil)!
precondition(cropPNG.width == 75 && cropPNG.height == 62)
let cropContext = CGContext(data: nil, width: 75, height: 62, bitsPerComponent: 8,
                            bytesPerRow: 300, space: colorSpace, bitmapInfo: alpha)!
cropContext.draw(cropPNG, in: CGRect(x: 0, y: 0, width: 75, height: 62))
let rows = Data(bytes: cropContext.data!, count: 300 * 62)
for row in 0..<62 {
    let offset = ((row + 24) * width + 48) * 4
    precondition(rows[(row * 300)..<(row * 300 + 300)] == beforeCrop[offset..<(offset + 300)])
}
try cropDocument.apply(.blur, inside: CGRect(x: 5, y: 4, width: 55, height: 45))
try cropDocument.undo()
try cropDocument.undo()
precondition(pixels(cropDocument.image) == beforeCrop)
try cropDocument.undo()
precondition(pixels(cropDocument.image) == pattern)
print("PASS: cropped PNG dimensions and exact pixels, edits before and after crop, multi-step undo")
let original = CGSize(width: 2848, height: 1852)
let enlarged = CGSize(width: 2848, height: 1532)
let fit = CanvasScale.fit.layout(image: original, viewport: enlarged)
let full = CanvasScale.width.layout(image: original, viewport: enlarged)
print("Fit",fit.size,"width mode",full.size)
precondition(full.size == original && fit.size.width < enlarged.width)
for image in [original, CGSize(width: 1179, height: 2556), CGSize(width: 2200, height: 340)] {
    for width in stride(from: 720, through: 2560, by: 10) {
        let frame = CGSize(width: width, height: 766)
        let result = CanvasScale.width.layout(image: image, viewport: frame)
        precondition(result.size.width == frame.width)
        precondition(abs(result.size.height - frame.width * image.height / image.width) < 0.501)
        let fit = CanvasScale.fit.layout(image: image, viewport: frame)
        precondition(fit.size.width <= frame.width && fit.size.height <= frame.height)
    }
}
print("PASS: 555 viewport cases")

let strip = CGSize(width: 20, height: 1000)
let pane = CGSize(width: 900, height: 500)
let capped = CanvasScale.width.layout(image: strip, viewport: pane)
precondition(capped.zoom == 8 && capped.size == CGSize(width: 80, height: 4000))
print("PASS: width mode caps narrow images at 800% without stretching them")

let fullDocument = RedactionImage(source)
try fullDocument.apply(.solid, inside: CGRect(x: 0, y: 0, width: width, height: height))
try verifySolidPNG(fullDocument, before: pattern, inside: CGRect(x: 0, y: 0, width: width, height: height))
let encoded = try fullDocument.pngData()
var offset = 8
var chunks = [String]()
while offset + 12 <= encoded.count {
    let length = encoded[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
    let chunk = String(decoding: encoded[(offset + 4)..<(offset + 8)], as: UTF8.self)
    precondition(!["iTXt","tEXt","zTXt","acTL","fcTL","fdAT"].contains(chunk))
    if chunk == "eXIf" {
        let reader = CGImageSourceCreateWithData(encoded as CFData, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(reader, 0, nil)! as NSDictionary
        print("PNG properties:", properties)
        precondition(properties[kCGImagePropertyGPSDictionary] == nil)
        let exif = properties[kCGImagePropertyExifDictionary] as? [String: Any] ?? [:]
        precondition(Set(exif.keys).isSubset(of: ["ColorSpace", "PixelXDimension", "PixelYDimension"]))
    }
    chunks.append(chunk)
    offset += length + 12
    if chunk == "IEND" { break }
}
precondition(offset == encoded.count && chunks.last == "IEND")
print("PASS: full solid PNG, checked metadata, no trailing bytes, text or extra frames", chunks)

let limited = RedactionImage(source)
precondition(limited.needsConfirmation(clearing: true))
precondition(!limited.needsConfirmation(clearing: false))
limited.markExported()
precondition(!limited.needsConfirmation(clearing: true))
for _ in 0..<35 { try limited.apply(.solid, inside: small) }
precondition(limited.needsConfirmation(clearing: true))
limited.markExported()
for _ in 0..<30 {
    precondition(limited.canUndo)
    try limited.undo()
    precondition(limited.needsConfirmation(clearing: true))
}
precondition(!limited.canUndo && limited.historyBytes == 0)
print("PASS: fresh capture, keep-on-close, export, changes, undo and 30-step limit")
let bounded = RedactionImage(source, byteLimit: 4096)
try bounded.apply(.solid, inside: small)
let charge = bounded.historyBytes
precondition(charge > 0 && charge <= 4096)
for _ in 0..<40 {
    try bounded.apply(.solid, inside: small)
    precondition(bounded.historyBytes <= 4096)
}
precondition(bounded.historyBytes == min(30, 4096 / charge) * charge)
try bounded.crop(to: overlap)
precondition(!bounded.canUndo && bounded.historyBytes == 0)
try bounded.apply(.solid, inside: CGRect(x: 0, y: 0, width: 2, height: 2))
try bounded.undo()
precondition(!bounded.canUndo && bounded.image.width == 75)
weak var released: RedactionImage?
do {
    var temporary: RedactionImage? = RedactionImage(source)
    try temporary?.apply(.solid, inside: area)
    released = temporary
    temporary = nil
}
precondition(released == nil)
print("PASS: byte budget, oversized crop clears stale patches, subsequent undo and document release")

let suiteName = "ScreenSnipTests." + UUID().uuidString
let settings = UserDefaults(suiteName: suiteName)!
defer { settings.removePersistentDomain(forName: suiteName) }
precondition(InterfaceLanguage.current(in: settings, preferred: ["zh-Hant-TW"]) == .taiwan)
precondition(InterfaceLanguage.current(in: settings, preferred: ["zh-Hans-CN"]) == .taiwan)
precondition(InterfaceLanguage.current(in: settings, preferred: ["ja-JP", "zh-Hant-TW"]) == .english)
precondition(InterfaceLanguage.current(in: settings, preferred: []) == .english)
InterfaceLanguage.english.save(in: settings)
precondition(InterfaceLanguage.current(in: UserDefaults(suiteName: suiteName)!) == .english)
InterfaceLanguage.taiwan.save(in: settings)
precondition(InterfaceLanguage.current(in: settings, preferred: ["en-US"]) == .taiwan)
settings.set("unsupported", forKey: "interfaceLanguage")
precondition(InterfaceLanguage.current(in: settings, preferred: ["en-US"]) == .english)
print("PASS: default language, persisted choice, switch back and fallback")

let projected = CanvasGeometry.pixels(for: CGRect(x: 10.5, y: 21, width: 2.1, height: 3),
                                      frame: CGRect(x: 10, y: 20, width: 40, height: 20),
                                      image: CGSize(width: 100, height: 50))
precondition(projected == CGRect(x: 1, y: 2, width: 6, height: 8))
let clipped = CanvasGeometry.pixels(for: CGRect(x: -5, y: 90, width: 160, height: 20),
                                    frame: CGRect(x: 0, y: 0, width: 100, height: 100),
                                    image: CGSize(width: 200, height: 200))
precondition(clipped == CGRect(x: 0, y: 180, width: 200, height: 20))
print("PASS: selection rounding and clipping at non-integer zoom")

let replay = RedactionImage(source)
let sequence: [(EditorTool, CGRect)] = [(.solid, area), (.blur, overlap), (.crop, overlap),
                                        (.mosaic, CGRect(x: 0, y: 0, width: 50, height: 50))]
var snapshots: [Data] = []
for (tool, rect) in sequence {
    try tool.apply(to: replay, inside: rect)
    snapshots.append(try replay.pngData())
}
for _ in sequence { try replay.undo() }
precondition(!replay.canUndo && replay.canRedo && pixels(replay.image) == pattern)
for expected in snapshots {
    replay.markExported()
    try replay.redo()
    let actual = try replay.pngData()
    precondition(actual == expected && replay.needsConfirmation(clearing: true))
}
precondition(!replay.canRedo)
try replay.undo()
try replay.apply(.solid, inside: CGRect(x: 2, y: 3, width: 6, height: 7))
precondition(!replay.canRedo)
for _ in 0..<30 { try limited.redo() }
precondition(limited.canUndo && !limited.canRedo)
try bounded.redo()
precondition(bounded.canUndo && bounded.historyBytes <= 4096 && !bounded.canRedo)
print("PASS: all tools, crop and redo, edit branching, export flag and history limits")

let originalPNG = try RedactionImage(source).pngData()
let decodedPNG = try ImageInput.data(originalPNG).decode()
precondition(pixels(decodedPNG) == pattern)
let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
try originalPNG.write(to: temporaryURL)
defer { try? FileManager.default.removeItem(at: temporaryURL) }
let decodedFile = try ImageInput.file(temporaryURL).decode()
precondition(pixels(decodedFile) == pattern)
do {
    _ = try ImageInput.data(Data("invalid".utf8)).decode()
    preconditionFailure("Invalid image accepted")
} catch ImageInput.Failure.unreadable {}
try ImageInput.checkSize(width: 8000, height: 6000)
for (w, h) in [(8001, 6000), (1, 32769), (Int.max, Int.max)] {
    do {
        try ImageInput.checkSize(width: w, height: h)
        preconditionFailure("Image exceeds import limit")
    } catch ImageInput.Failure.tooLarge {}
}
print("PASS: PNG file and data inputs, corrupt data, dimension and pixel limits")

func fixture(_ type: String, orientation: Int) -> Data {
    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
    let properties: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "ScreenSnipTest"]
    ]
    CGImageDestinationAddImage(writer, source, properties as CFDictionary)
    precondition(CGImageDestinationFinalize(writer))
    return data as Data
}
for type in ["public.jpeg", "public.tiff"] {
    let rotated = try ImageInput.data(fixture(type, orientation: 6)).decode()
    precondition(rotated.width == height && rotated.height == width)
    let cleaned = try RedactionImage(rotated).pngData()
    precondition(cleaned.range(of: Data("ScreenSnipTest".utf8)) == nil)
}
print("PASS: JPEG and TIFF orientation, metadata removed on PNG export")

if CommandLine.arguments.contains("--web-scroll") {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        checkScrollingWebPage()
    }
}

if CommandLine.arguments.contains("--stress") {
    try MainActor.assumeIsolated {
        _ = NSApplication.shared
        try AppController().checkPressure(source)
    }
}

if CommandLine.arguments.contains("--benchmark") {
    try runBenchmarks()
}

if CommandLine.arguments.contains("--appkit") {
    try MainActor.assumeIsolated { try checkAppKit(png: originalPNG, file: temporaryURL) }
    try MainActor.assumeIsolated { try AppController().checkEditorCopy(source) }
    try MainActor.assumeIsolated { try AppController().checkRelease223(source) }
    let heic = try ImageInput.data(fixture("public.heic", orientation: 1)).decode()
    precondition(heic.width == width && heic.height == height)
    print("PASS: HEIC import at original dimensions")
}

try checkAnnotations(source)
checkCaptureSettings()
#if compiler(>=6.0)
if #available(macOS 14.4, *), CommandLine.arguments.contains("--window-check") {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        checkWindowCapture()
        checkFrozenOverlay()
    }
}
#endif
try checkPrivacy(source)
checkDenseLayout()
if CommandLine.arguments.contains("--vision") { try checkVision() }

let presentation = PresentationImage(width: width)
let plain = try presentation.render(source)
precondition(pixels(plain) == pattern)
for format in PresentationImage.Format.allCases {
    var style = PresentationImage(format: format, background: .ocean, width: width * 2, padding: 24, radius: 16, shadow: true)
    let output = try style.render(source)
    let file = try style.encode(output)
    let reader = CGImageSourceCreateWithData(file as CFData, nil)!
    precondition(CGImageSourceGetType(reader)! as String == format.type.identifier)
    let decoded = try ImageInput.data(file).decode()
    precondition(decoded.width == width * 2 + 48 && decoded.height == height * 2 + 48)
    style.shadow = false
    let flat = try style.render(source)
    precondition(pixels(flat) != pixels(output))
    style.background = .clear
    let transparent = try style.render(source)
    let corner = pixels(transparent)
    precondition(corner[3] == (format == .jpeg ? 255 : 0))
}
do {
    _ = try PresentationImage(width: 32768).dimensions(source)
    preconditionFailure("Oversized export")
} catch ImageInput.Failure.tooLarge {}
print("PASS: PNG JPEG TIFF, dimensions, plain pixel fidelity, shadow, alpha and export size limit")
let history = CaptureHistory()
history.record(source)
precondition(history.images.isEmpty)
history.enable(true)
for _ in 0..<12 { history.record(source) }
history.record(plain)
precondition(history.images.count == 10 && history.images.first === plain)
history.clear()
precondition(history.enabled && history.images.isEmpty)
history.record(source)
history.enable(false)
precondition(history.images.isEmpty && !history.enabled)
print("PASS: optional history is off by default, newest first, capped, cleared and released on disable")
if CommandLine.arguments.contains("--appkit") {
    MainActor.assumeIsolated {
        let dialog = ExportDialog(source)
        precondition(dialog.style.width == width && dialog.style.format == .png)
        print("PASS: export panel initializes with original dimensions and PNG")
    }
}
try checkStitching(source)
try checkLongPages(source)
if CommandLine.arguments.contains("--recording") {
    MainActor.assumeIsolated { checkRecording() }
}

precondition(MaskColor.load(settings) == .black)
for mask in MaskColor.palette + [MaskColor(0x2357ab)] {
    mask.save(settings)
    precondition(MaskColor.load(settings) == mask)
    let test = RedactionImage(transparentSource)
    try EditorTool.solid.apply(to: test, inside: area, color: mask)
    let first = try test.pngData()
    try test.redact([overlap], color: .black)
    let second = try test.pngData()
    try test.undo()
    try test.undo()
    try test.redo()
    let repeated = try test.pngData()
    precondition(repeated == first)
    try test.redo()
    let again = try test.pngData()
    precondition(again == second)
    let batch = RedactionImage(transparentSource)
    try batch.redact([area], color: mask)
    let expected = [UInt8(mask.rgb >> 16), UInt8(mask.rgb >> 8 & 255), UInt8(mask.rgb & 255), UInt8(255)]
    for encoded in [first, try batch.pngData()] {
        let decoded = try ImageInput.data(encoded).decode()
        let bytes = pixels(decoded)
        for y in 8..<47 {
            for x in 13..<84 {
                let pos = (y * width + x) * 4
                precondition(Array(bytes[pos..<(pos + 4)]) == expected)
            }
        }
        let sampled = try MaskColor.sample(decoded, at: CGPoint(x: 13.25, y: 8.5))
        precondition(sampled == mask)
    }
}
do {
    _ = try MaskColor.sample(transparentSource, at: .zero)
    preconditionFailure("Transparent sample accepted")
} catch ImageError.rendering {}
print("PASS: palette and custom RGB, persistence, opaque manual and batch PNG pixels, redo and eyedropper")

let copiedHistory = CaptureHistory()
copiedHistory.enable(true)
copiedHistory.record(plain)
copiedHistory.record(source)
let copiedCapture = RedactionImage(source, isCapture: true)
try copiedCapture.apply(.solid, inside: area)
copiedHistory.forget(RedactionImage(source))
precondition(copiedHistory.images.count == 2)
copiedHistory.forget(copiedCapture)
precondition(copiedHistory.images.count == 1 && copiedHistory.images[0] === plain)
print("PASS: forgetting an edited capture preserves imports and unrelated history")
