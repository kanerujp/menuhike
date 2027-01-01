import AppKit

extension NSStatusItem {
    /// Sets the width macOS would give the image at this spacing. Relies on the app's own spacing being 0, see main.swift.
    func fit(_ spacing: Int) {
        let width = (button?.image?.size.width ?? 0) + CGFloat(spacing)
        if length != width { length = width }
    }
}

/// The "mh" in the menu bar: solid while icons are hidden, faded while they are showing.
final class MarkItem: NSObject {
    var onClick: () -> Void = {}
    var onSettings: () -> Void = {}
    var onUndo: () -> Void = {}
    var isShowing = false { didSet { refresh() } }
    var spacing = Spacing.standard { didSet { item.fit(spacing) } }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let solid = MarkItem.image()
    private let faded = MarkItem.image(opacity: 0.45)

    override init() {
        super.init()
        item.autosaveName = "MenuHikeMark"
        item.button?.target = self
        item.button?.action = #selector(click)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel("Menu Hike")
        refresh()
    }

    private func refresh() {
        item.button?.image = isShowing ? faded : solid
        item.fit(spacing)
        item.button?.toolTip = isShowing ? String(localized: "Click to hide the icons") : String(localized: "Click to show the hidden icons")
        item.button?.setAccessibilityValue(isShowing ? String(localized: "Showing") : String(localized: "Hiding"))
    }

    @objc private func click() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return onClick() }
        let menu = NSMenu()
        let settings = menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Restore Icons and Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let undo = menu.addItem(withTitle: String(localized: "Undo Everything and Quit…"), action: #selector(undoEverything), keyEquivalent: "")
        undo.target = self
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func openSettings() { onSettings() }
    // After the menu has closed, because what follows shows a message.
    @objc private func undoEverything() { DispatchQueue.main.async { self.onUndo() } }

    /// Both states share one canvas, so the neighbours never move.
    static func image(opacity: CGFloat = 1) -> NSImage {
        let mark = Bundle.main.url(forResource: "menubar-mh", withExtension: "svg").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        let size = NSSize(width: 24, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            mark.draw(in: NSRect(x: (size.width - mark.size.width) / 2, y: (size.height - mark.size.height) / 2,
                                 width: mark.size.width, height: mark.size.height),
                      from: .zero, operation: .sourceOver, fraction: opacity)
            return true
        }
        image.isTemplate = true
        return image
    }
}
