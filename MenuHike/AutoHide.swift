import AppKit

/// Hides the icons again a while after they were shown, but not while the user is still busy with them.
final class AutoHide {
    var onTimeUp: () -> Void = {}
    private var timer: Timer?
    private var countdown = IdleCountdown(delay: 0, now: 0)
    /// Panels that were already open when the icons appeared. Some apps always have one, and it mustn’t hold up the count.
    private var before: Set<Int> = []
    private var delay = 0

    /// Call whenever something changes. The count starts when `isShowing` turns true or the delay is changed.
    func update(isShowing: Bool, delay: Int) {
        guard isShowing, delay > 0 else { return stop() }
        guard timer == nil || delay != self.delay else { return }
        stop()
        self.delay = delay
        before = Set(Self.openPanels())
        countdown = IdleCountdown(delay: TimeInterval(delay), now: ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() { timer?.invalidate(); timer = nil }

    private func tick() {
        let inUse = Self.isPointerInMenuBar || Self.openPanels().contains { !before.contains($0) }
        guard countdown.isOver(now: ProcessInfo.processInfo.systemUptime, inUse: inUse) else { return }
        stop()
        onTimeUp()
    }

    private static var isPointerInMenuBar: Bool {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            return NSRect(x: screen.frame.minX, y: screen.frame.maxY - bar, width: screen.frame.width, height: bar + 1).contains(pointer)
        }
    }

    /// Menus and the panels that open from menu bar icons float above ordinary windows and hang from the top of the screen.
    private static func openPanels() -> [Int] {
        guard let main = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        // Window bounds are measured down from the top of the main screen.
        let tops = NSScreen.screens.map { main.frame.maxY - $0.frame.maxY }
        return windows.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int, layer > 0,
                  let id = window[kCGWindowNumber as String] as? Int,
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  bounds.height > 60 else { return nil }
            let isMenu = layer == Int(CGWindowLevelForKey(.popUpMenuWindow))
            return isMenu || tops.contains { (0...60).contains(bounds.minY - $0) } ? id : nil
        }
    }
}
