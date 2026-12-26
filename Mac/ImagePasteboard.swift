import AppKit
import UniformTypeIdentifiers

extension ImageInput {
    static var pasteboardTypes: [NSPasteboard.PasteboardType] {
        [.fileURL] + types.map { NSPasteboard.PasteboardType($0.identifier) }
    }

    @MainActor static func accepts(_ board: NSPasteboard) -> Bool {
        board.pasteboardItems?.count == 1 && board.availableType(from: pasteboardTypes) != nil
    }

    @MainActor init?(from board: NSPasteboard) {
        guard Self.accepts(board), let type = board.availableType(from: Self.pasteboardTypes) else { return nil }
        if type == .fileURL {
            guard let url = board.readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true])?.first as? URL else { return nil }
            self = .file(url)
        } else {
            guard let data = board.data(forType: type) else { return nil }
            self = .data(data)
        }
    }
}
