import Foundation
import CoreGraphics
import ImageIO

func checkAnnotations(_ image: CGImage) throws {
    let origin = CGPoint(x: 26, y: 24)
    let end = CGPoint(x: 96, y: 70)
    let original = pixels(image)
    precondition(Set(EditorTool.allCases.map { $0.key }).count == EditorTool.allCases.count)
    for kind in Annotation.Kind.allCases {
        let doc = RedactionImage(image)
        let label = kind == .number ? "1" : "文字Ab"
        var mark = Annotation(kind, ink: .standard, at: origin, text: label)
        if kind != .text && kind != .number { mark.extend(to: end) }
        doc.markExported()
        doc.put(mark)
        precondition(!doc.isExported && doc.canUndo && doc.annotations.count == 1)
        let output = try doc.pngData()
        let png = try ImageInput.data(output).decode()
        let rendered = try doc.flattened()
        precondition(pixels(png) == pixels(rendered) && pixels(png) != original)
        precondition(pixels(doc.image) == original && output.range(of: Data("文字Ab".utf8)) == nil)
        let hit = kind == .ellipse ? CGPoint(x: 61, y: 24) : origin
        precondition(mark.hits(hit, tolerance: 2))
        let translated = mark.translated(x: 7, y: -3)
        doc.put(translated)
        precondition(doc.annotations == [translated])
        doc.remove(mark.id)
        precondition(doc.annotations.isEmpty)
        try doc.undo()
        precondition(doc.annotations == [translated])
        try doc.undo()
        let restored = try doc.pngData()
        precondition(restored == output)
        try doc.undo()
        precondition(doc.annotations.isEmpty && !doc.canUndo)
        try doc.redo()
        try doc.redo()
        try doc.redo()
        precondition(doc.annotations.isEmpty && !doc.canRedo)
    }
    print("PASS: seven annotation tools, flattened PNG, hit testing, movement, removal and undo/redo")

    let doc = RedactionImage(image)
    let badge = Annotation(.number, ink: .standard, at: origin, text: "1")
    doc.put(badge)
    precondition(doc.nextNumber == 2)
    var text = Annotation(.text, ink: .standard, at: CGPoint(x: 40, y: 32), text: "draft")
    doc.put(text)
    text.text = "final"
    text.ink.width = 6
    text.ink.blue = 1
    doc.put(text)
    try doc.undo()
    precondition(doc.annotations.last?.text == "draft")
    try doc.redo()
    precondition(doc.annotations.last == text)
    let crop = CGRect(x: 38, y: 26, width: 90, height: 65)
    try doc.crop(to: crop)
    precondition(doc.annotations.last?.points.first == CGPoint(x: 2, y: 6))
    let cropped = try doc.pngData()
    try doc.undo()
    precondition(doc.annotations == [badge, text])
    try doc.redo()
    let replayed = try doc.pngData()
    precondition(cropped == replayed)
    try doc.undo()
    doc.remove(badge.id)
    precondition(doc.nextNumber == 1 && !doc.canRedo)
    print("PASS: label editing, style and numbering, crop translation, branching history")

    let line = RedactionImage(image)
    var pen = Annotation(.pen, ink: Ink(red: 1, green: 0, blue: 0, width: 6), at: CGPoint(x: 5, y: 20))
    pen.extend(to: CGPoint(x: 125, y: 20))
    line.put(pen)
    let marked = try line.flattened()
    let markPixels = pixels(marked)
    func pixel(_ bytes: Data, _ x: Int, _ y: Int) -> [UInt8] {
        let index = 4 * (y * image.width + x)
        return Array(bytes[index..<(index + 4)])
    }
    precondition(pixel(markPixels, 55, 20) == [255, 0, 0, 255])
    let mask = CGRect(x: 45, y: 15, width: 25, height: 16)
    try line.apply(.solid, inside: mask)
    let flattened = try ImageInput.data(line.pngData()).decode()
    let masked = pixels(flattened)
    for y in 15..<31 {
        for x in 45..<70 { precondition(pixel(masked, x, y) == [0, 0, 0, 255]) }
    }
    let moved = line.annotations[0].translated(x: 0, y: 30)
    line.put(moved)
    let shifted = try line.flattened()
    precondition(pixel(pixels(shifted), 55, 50) == pixel(original, 55, 50))
    try line.undo()
    try line.undo()
    let unmasked = try line.flattened()
    precondition(pixels(unmasked) == markPixels)
    for effect in [Effect.mosaic, .blur] {
        let control = RedactionImage(marked)
        try control.apply(effect, inside: mask)
        try line.apply(effect, inside: mask)
        let actual = try line.flattened()
        precondition(pixels(actual) == pixels(control.image))
        try line.undo()
    }
    print("PASS: later redaction covers marks, cutouts move with marks, mosaic/blur match composited pixels")
}
