import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var mark: MarkItem?
    private let stats = StatItems()
    private let spacers = EmptyIconItems()
    private let autoHide = AutoHide()
    private var window: NSWindow?
    private var terminate: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        // A plain kill should put the icons back too.
        signal(SIGTERM, SIG_IGN)
        terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate?.setEventHandler { NSApp.terminate(nil) }
        terminate?.resume()

        let mark = MarkItem()
        mark.onClick = { [weak self] in self?.markClicked() }
        mark.onSettings = { [weak self] in self?.showSettings() }
        self.mark = mark
        stats.onSettings = { [weak self] in self?.showSettings() }
        autoHide.onTimeUp = { [weak self] in self?.model.setHiding(true) }
        model.onChange = { [weak self] in self?.refresh() }
        model.start()
        refresh()
        if !model.hasAccess || model.applied.isEmpty { showSettings() }
    }

    /// Opening the app again is the way in when the mark itself is out of sight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if model.hasAccess { model.setHiding(false) }
    }

    private func markClicked() {
        guard model.hasAccess, !model.applied.isEmpty else { return showSettings() }
        if !model.setHiding(!model.isHiding) { showSettings() }
    }

    private func refresh() {
        stats.showsExternalAddress = model.showsExternalAddress
        stats.look = model.look
        window?.appearance = model.look.appearance
        stats.spacing = model.spacing
        mark?.spacing = model.spacing
        stats.show(model.stats)
        spacers.show(model.spacers)
        mark?.isShowing = !(model.isHiding || !model.hasAccess)
        autoHide.update(isShowing: model.hasAccess && !model.isHiding && !model.applied.isEmpty, delay: model.autoHide)
    }

    private func showSettings() {
        model.reload()
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, tab: model.hasAccess && !model.applied.isEmpty ? .general : .icons)))
            w.title = "Menu Hike"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.appearance = model.look.appearance
            w.setContentSize(NSSize(width: 560, height: 620))
            w.center()
            window = w
        }
        spacers.isOutlined = true
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) { spacers.isOutlined = false }

    /// Not shown while the app is an accessory, but it makes ⌘W and ⌘Q work in the settings window.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
        sub.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        sub.addItem(withTitle: String(localized: "Quit Menu Hike"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = sub
        menu.addItem(item)
        return menu
    }
}
