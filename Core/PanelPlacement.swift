import Foundation

/// Where a panel goes: its top right under the menu bar, centred on the number, always inside the screen.
nonisolated enum PanelPlacement {
    struct Place: Equatable { var frame: CGRect, arrowX: CGFloat }

    /// The centre of the clicked item. Its own frame is used only if the pointer really is over it:
    /// macOS 27 draws the menu bar in another process, so the frame can be wrong.
    static func anchorX(item: CGRect?, pointer: CGPoint, clicked: Bool) -> CGFloat {
        guard let item, item.width > 0 else { return pointer.x }
        if clicked, pointer.x < item.minX - 4 || pointer.x > item.maxX + 4 { return pointer.x }
        return item.midX
    }

    /// The bottom edge of the menu bar. With an auto-hiding bar the visible area reaches the top, so its height is taken off.
    static func barBottom(screen: CGRect, visible: CGRect, barHeight: CGFloat) -> CGFloat {
        visible.maxY < screen.maxY ? visible.maxY : screen.maxY - barHeight
    }

    static func place(size: CGSize, anchorX: CGFloat, barBottom: CGFloat, screen: CGRect, margin: CGFloat, arrowInset: CGFloat) -> Place {
        // `size` includes a transparent margin at the sides, which may leave the screen.
        let low = screen.minX + 8 - margin, high = screen.maxX - 8 + margin - size.width
        let x = min(max(anchorX - size.width / 2, low), max(low, high)).rounded()
        let arrow = min(max(anchorX - x, margin + arrowInset), size.width - margin - arrowInset)
        return Place(frame: CGRect(x: x, y: barBottom - size.height, width: size.width, height: size.height), arrowX: arrow)
    }
}

/// The scale of the network graph: four even steps that are easy to read.
nonisolated struct RateScale: Equatable {
    let top: Double, unit: String, labels: [String]

    init(peak: Double) {
        let target = max(peak, 1) / 4
        let power = pow(10, floor(log10(target)))
        let step = max(5000, [1, 2, 5, 10].map { $0 * power }.first { $0 >= target * 0.999 } ?? power * 10)
        top = step * 4
        let divisor: Double = top >= 1_000_000 ? 1_000_000 : 1000
        unit = divisor == 1000 ? "KB/s" : "MB/s"
        labels = (0...4).reversed().map { String(format: "%g", Double($0) * step / divisor) }
    }
}
