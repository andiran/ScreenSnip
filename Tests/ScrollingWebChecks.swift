import AppKit
import WebKit

// Scroll a local WebKit page. Read only the view's own snapshots.
@MainActor func checkScrollingWebPage() {
    var finished = false
    Task { @MainActor in
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 600), configuration: config)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let rows = (0..<1200).map { i in
            "<div style='background:rgb(\(i*31%255),\(i*59%253),\(i*71%251))'>Sample record \(i)</div>"
        }.joined()
        view.loadHTMLString("<style>body{margin:0}div{height:30px}::-webkit-scrollbar{display:none}</style>" + rows, baseURL: nil)
        do {
            while view.isLoading { try await Task.sleep(for: .milliseconds(30)) }
            let snapshot = WKSnapshotConfiguration()
            snapshot.afterScreenUpdates = true
            var sequence = ScrollSequence()
            var expected = 0
            for y in stride(from: 0, through: 35400, by: 300) {
                let value = try await view.evaluateJavaScript("window.scrollTo(0,\(y)); window.scrollY")
                precondition(value as? Int == y)
                let pic = try await view.takeSnapshot(configuration: snapshot)
                guard let image = pic.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw ImageError.rendering }
                expected = image.height * 60
                try sequence.append(image)
            }
            let pages = try sequence.finish()
            let total = pages.reduce(0) { $0 + $1.height }
            print("WebKit rows:", total, "expected:", expected, "pages:", pages.count)
            precondition(total == expected && pages.count >= 3)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            for page in pages {
                let doc = RedactionImage(page)
                for y in [0, page.height / 2, page.height - 60] {
                    let box = CGRect(x: 0, y: y, width: 120, height: 60)
                    for effect in [Effect.mosaic, .blur, .solid] {
                        try doc.apply(effect, inside: box)
                        try doc.undo()
                        try doc.redo()
                    }
                }
                let png = try doc.pngData()
                try PNGClipboard.write(png, to: board)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
                defer { try? FileManager.default.removeItem(at: url) }
                try png.write(to: url)
                let copies = try [ImageInput.file(url).decode(), ImageInput.data(board.data(forType: .png)!).decode()]
                for copy in copies {
                    precondition(copy.height == page.height && copy.width == page.width)
                    for y in [0, page.height / 2, page.height - 60] {
                        let crop = copy.cropping(to: CGRect(x: 0, y: y, width: 120, height: 60))!
                        let data = pixels(crop)
                        precondition(data.enumerated().allSatisfy { $0.element == ($0.offset % 4 == 3 ? 255 : 0) })
                    }
                }
            }
            print("PASS: 119 local WebKit snapshots, page edits, undo/redo, private pasteboard and PNG verification")
            finished = true
        } catch { fatalError("WebKit scrolling test: \(error)") }
    }
    let deadline = Date().addingTimeInterval(120)
    while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    precondition(finished)
}
