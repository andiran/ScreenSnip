import Foundation

enum EditorTool: Equatable, CaseIterable {
    case mosaic, blur, solid, crop, select
    case mark(Annotation.Kind)

    static let effects: [Self] = [.solid, .mosaic, .blur, .crop]
    static let drawing: [Self] = [.select] + Annotation.Kind.allCases.map(Self.mark)
    static let allCases = effects + drawing

    var label: String {
        switch self {
        case .mosaic: return L.mosaic
        case .blur: return L.blur
        case .solid: return L.solid
        case .crop: return L.crop
        case .select: return L.text("選取", "Select")
        case .mark(.arrow): return L.text("箭頭", "Arrow")
        case .mark(.rectangle): return L.text("矩形", "Rectangle")
        case .mark(.ellipse): return L.text("橢圓", "Ellipse")
        case .mark(.text): return L.text("文字", "Text")
        case .mark(.number): return L.text("編號", "Number")
        case .mark(.pen): return L.text("畫筆", "Pen")
        case .mark(.highlighter): return L.text("螢光筆", "Highlighter")
        }
    }

    var key: String {
        switch self {
        case .mosaic: return "m"
        case .blur: return "b"
        case .solid: return "s"
        case .crop: return "c"
        case .select: return "v"
        case .mark(.arrow): return "a"
        case .mark(.rectangle): return "r"
        case .mark(.ellipse): return "o"
        case .mark(.text): return "t"
        case .mark(.number): return "n"
        case .mark(.pen): return "p"
        case .mark(.highlighter): return "h"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .mark(.arrow): return "arrow.up.right"
        case .mark(.rectangle): return "rectangle"
        case .mark(.ellipse): return "circle"
        case .mark(.text): return "textformat"
        case .mark(.number): return "1.circle"
        case .mark(.pen): return "pencil.tip"
        case .mark(.highlighter): return "highlighter"
        case .solid: return "rectangle.fill"
        case .mosaic: return "square.grid.3x3.fill"
        case .blur: return "drop"
        case .crop: return "crop"
        }
    }

    var hint: String {
        switch self {
        case .select: return L.text("點選標註並拖移，按 Delete 刪除，按兩下文字可修改。", "Drag a mark to move it. Delete removes it. Double-click text to edit.")
        case .mark(.text): return L.text("點一下圖片加入文字。", "Click to add text.")
        case .mark(.number): return L.text("點一下圖片加入下一個編號。", "Click to place the next number.")
        case .mark: return label + L.text(" · 拖曳繪製，按 V 選取標註。", " · Drag to draw. Press V to select marks.")
        case .crop: return L.cropHint
        default: return L.redactHint
        }
    }

    func apply(to document: RedactionImage, inside area: CGRect, color: MaskColor = .black) throws {
        switch self {
        case .mosaic: try document.apply(.mosaic, inside: area)
        case .blur: try document.apply(.blur, inside: area)
        case .solid: try document.apply(.solid, inside: area, color: color)
        case .crop: try document.crop(to: area)
        case .select, .mark: throw ImageError.rendering
        }
    }
}
