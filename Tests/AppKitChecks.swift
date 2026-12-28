import AppKit

// Optional local checks requiring a macOS login session. Never use the user's clipboard.
@MainActor func checkAppKit(png: Data, file: URL) throws {
    _ = NSApplication.shared
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    precondition(board.setData(png, forType: .png))
    guard case let .data(bytes) = ImageInput(from: board) else { preconditionFailure("PNG paste") }
    precondition(bytes == png)
    board.clearContents()
    precondition(board.writeObjects([file as NSURL]))
    guard case let .file(url) = ImageInput(from: board) else { preconditionFailure("File drop") }
    let image = try ImageInput.file(url).decode()
    board.clearContents()
    precondition(board.setString("no image", forType: .string))
    precondition(!ImageInput.accepts(board))
    board.clearContents()
    precondition(board.writeObjects([file as NSURL, file.appendingPathExtension("jpg") as NSURL]))
    precondition(!ImageInput.accepts(board))
    print("PASS: private pasteboard PNG, Finder file URL, text and multiple-file rejection")

    let canvas = ImageCanvas(frame: CGRect(x: 0, y: 0, width: 780, height: 240))
    let empty = EmptyState()
    empty.install(on: canvas, target: canvas, openAction: NSSelectorFromString("display"),
                  pasteAction: NSSelectorFromString("display"))
    canvas.layoutSubtreeIfNeeded()
    precondition(!empty.view.frame.isEmpty && canvas.bounds.contains(empty.view.frame))
    let actions = (empty.view.arrangedSubviews.last as! NSStackView).arrangedSubviews as! [NSButton]
    precondition(actions.count == 2 && actions.allSatisfy { $0.isEnabled && !$0.title.isEmpty })
    empty.refresh(loading: true)
    precondition(actions.allSatisfy { !$0.isEnabled })
    empty.view.isHidden = true
    canvas.image = image
    canvas.resize(to: canvas.bounds.size, mode: .fit)
    precondition(canvas.zoom == 1)
    print("PASS: empty state fits compact canvas, loading controls and image layout")
    checkAnnotationBar(image: image)
    try checkCaptureControls(image: image, board: board)
    checkFrozenCapture()
}

@MainActor func checkAnnotationBar(image: CGImage) {
    let bar = AnnotationBar()
    bar.update(tool: .solid, editable: true, selected: false)
    let picker = bar.view.arrangedSubviews[0] as! NSPopUpButton
    precondition(picker.titleOfSelectedItem == L.solid && picker.numberOfItems == 12)
    let palette = bar.view.arrangedSubviews.dropFirst().compactMap { $0 as? NSPopUpButton }.first { $0.item(at: 0)?.image != nil }!
    let well = bar.view.arrangedSubviews.dropFirst().compactMap { $0 as? NSColorWell }.first!
    precondition(well.isEnabled && !palette.isHidden)
    var mask: MaskColor?
    bar.onStyle = { mask = MaskColor(ink: $0) }
    palette.selectItem(at: 1)
    _ = palette.sendAction(palette.action, to: palette.target)
    precondition(mask == MaskColor(0xffffff))
    well.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.2)
    _ = well.sendAction(well.action, to: well.target)
    precondition(mask == MaskColor(0xff0000))
    print("PASS: solid palette buttons and alpha-independent color well")
    var chosen: EditorTool?
    bar.onTool = { chosen = $0 }
    for (index, tool) in EditorTool.allCases.enumerated() {
        precondition(picker.item(at: index)?.image != nil)
        picker.selectItem(at: index)
        _ = picker.sendAction(picker.action, to: picker.target)
        precondition(chosen == tool)
    }
    let delete = bar.view.arrangedSubviews.last as! NSButton
    precondition(!delete.isEnabled)
    bar.update(tool: .select, editable: true, selected: true)
    precondition(delete.isEnabled)
    let weight = bar.view.arrangedSubviews.dropFirst().compactMap { $0 as? NSPopUpButton }.first { !$0.isHidden }!
    var ink: Ink?
    bar.onStyle = { ink = $0 }
    weight.selectItem(withTitle: "8 px")
    _ = weight.sendAction(weight.action, to: weight.target)
    precondition(ink?.width == 8)
    print("PASS: toolbar symbols, tool dispatch, style change and selection controls")

    let canvas = ImageCanvas(frame: .zero)
    canvas.image = image
    canvas.resize(to: CGSize(width: 274, height: 206), mode: .fit)
    var committed: Annotation?
    canvas.onCommit = { committed = $0 }
    canvas.tool = .mark(.arrow)
    canvas.begin(at: CGPoint(x: 100, y: 140), clicks: 1)
    canvas.finish(at: CGPoint(x: 40, y: 30))
    precondition(committed?.points == [CGPoint(x: 50, y: 70), CGPoint(x: 20, y: 15)])
    canvas.annotations = [committed!]
    canvas.tool = .select
    canvas.begin(at: CGPoint(x: 100, y: 140), clicks: 1)
    canvas.finish(at: CGPoint(x: 130, y: 160))
    precondition(committed?.points.first == CGPoint(x: 65, y: 80))
    canvas.tool = .mark(.pen)
    committed = nil
    canvas.begin(at: CGPoint(x: 12, y: 20), clicks: 1)
    canvas.change(at: CGPoint(x: 42, y: 22))
    canvas.cancelOperation(nil)
    canvas.finish(at: CGPoint(x: 72, y: 30))
    precondition(committed == nil)
    canvas.tool = .mark(.number)
    canvas.nextNumber = 3
    canvas.begin(at: CGPoint(x: 70, y: 80), clicks: 1)
    precondition(committed?.text == "3")
    canvas.tool = .mark(.text)
    canvas.onText = { committed = $0 }
    canvas.begin(at: CGPoint(x: 70, y: 80), clicks: 1)
    precondition(committed?.kind == .text)
    committed!.text = "ABC"
    canvas.annotations = [committed!]
    committed = nil
    canvas.tool = .select
    canvas.begin(at: CGPoint(x: 78, y: 84), clicks: 2)
    precondition(committed?.text == "ABC")
    print("PASS: scaled canvas gestures, reverse arrow, drag, cancel, number placement and text re-edit")
}
