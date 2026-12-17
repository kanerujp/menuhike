import AppKit

/// The empty icons in the menu bar. They can’t be seen, so they get an outline while the settings window is open.
final class EmptyIconItems: NSObject {
    var isOutlined = false { didSet { if isOutlined != oldValue { items.values.forEach(draw) } } }
    private var items: [Int: NSStatusItem] = [:]

    static func name(_ id: Int) -> String { "MenuHike.spacer.\(id)" }

    func show(_ spacers: [EmptyIcon]) {
        for (id, item) in items where !spacers.contains(where: { $0.id == id }) { item.isVisible = false }
        for spacer in spacers {
            let item = items[spacer.id] ?? make(spacer)
            items[spacer.id] = item
            if item.length != CGFloat(spacer.width) { item.length = CGFloat(spacer.width); draw(item) }
            item.isVisible = true
        }
    }

    private func make(_ spacer: EmptyIcon) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: CGFloat(spacer.width))
        item.autosaveName = Self.name(spacer.id)
        // A click does nothing, so it shouldn’t look like it does.
        (item.button?.cell as? NSButtonCell)?.highlightsBy = []
        item.button?.setAccessibilityLabel(String(localized: "Empty Icon"))
        draw(item)
        return item
    }

    private func draw(_ item: NSStatusItem) { item.button?.image = isOutlined ? Self.outline(item.length) : nil }

    static func outline(_ width: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            path.setLineDash([2, 2], count: 2, phase: 0)
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
