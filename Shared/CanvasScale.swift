import CoreGraphics

enum CanvasScale {
    case width, fit, manual(CGFloat)

    func layout(image: CGSize, viewport: CGSize) -> (size: CGSize, zoom: CGFloat) {
        let widthScale = viewport.width / image.width
        let fitScale = min(widthScale, viewport.height / image.height)
        let scale: CGFloat
        switch self {
        // Capped at 800% of Fit so a tall, narrow crop doesn't become enormous.
        case .width: scale = min(widthScale, fitScale * 8)
        case .fit: scale = fitScale
        case .manual(let zoom): scale = fitScale * max(0.25, zoom)
        }
        let width = self.isFullWidth && scale == widthScale ? viewport.width : max(1, (image.width * scale).rounded())
        let height = max(1, (image.height * scale).rounded())
        return (CGSize(width: width, height: height), scale / fitScale)
    }

    private var isFullWidth: Bool {
        if case .width = self { return true }
        return false
    }
}

enum CanvasGeometry {
    // Round outwards so edge pixels are covered even at fractional zoom.
    static func pixels(for selection: CGRect, frame: CGRect, image: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return .null }
        let xScale = image.width / frame.width
        let yScale = image.height / frame.height
        let x = floor((selection.minX - frame.minX) * xScale)
        let y = floor((selection.minY - frame.minY) * yScale)
        let right = ceil((selection.maxX - frame.minX) * xScale)
        let bottom = ceil((selection.maxY - frame.minY) * yScale)
        let pixels = CGRect(x: x, y: y, width: right - x, height: bottom - y)
        return pixels.intersection(CGRect(origin: .zero, size: image))
    }
}
