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
    private var endsQuietly = false
    /// Sent by a second copy before it quits.
    static let showSettings = Notification.Name("jp.kaneru.menuhike.showSettings")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        // A plain kill should put the icons back too.
        signal(SIGTERM, SIG_IGN)
        terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate?.setEventHandler { [weak self] in self?.endsQuietly = true; NSApp.terminate(nil) }
        terminate?.resume()

        // Quitting still puts back anything left hidden by an earlier run.
        guard UntestedSystemAlert.allows() else { return NSApp.terminate(nil) }

        let mark = MarkItem()
        mark.onClick = { [weak self] in self?.markClicked() }
        mark.onSettings = { [weak self] in self?.showSettings() }
        mark.onUndo = { [weak self] in self?.undoEverything() }
        self.mark = mark
        stats.onSettings = { [weak self] in self?.showSettings() }
        autoHide.onTimeUp = { [weak self] in
            // Nobody may be looking, so a failure opens the window that explains it, as a click on the mark does.
            if self?.model.setHiding(true) != .done { self?.showSettings() }
        }
        model.onChange = { [weak self] in self?.refresh() }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(otherCopyOpened), name: Self.showSettings, object: nil)
        model.start()
        refresh()
        // Told in their own alerts, so another message in the window can't hide them.
        if model.lostRecord {
            Self.tell(String(localized: "Some icons may not come back by themselves"), AppModel.recordProblem)
            model.forgetLostRecord()
        }
        if !CrashWatch.isRunning {
            Self.tell(String(localized: "Hidden icons aren’t safe from a force quit"), String(localized: "If Menu Hike is force quit now, hidden icons won’t come back by themselves. Quit it and open it again to fix this."))
        }
        if !model.hasAccess || model.applied.isEmpty || model.problem != nil { showSettings() }
    }

    /// Opening the app again is the way in when the mark itself is out of sight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        let restored = model.restore()
        // macOS can start the app again if it ends while the menu bar is still being redrawn.
        RunLoop.main.run(until: .now + (model.restartPartsIfBehind() ? 2 : 0.4))
        CrashWatch.endedNormally()
        let isLoggingOut = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        guard !restored, !endsQuietly, !isLoggingOut else { return }
        Self.tellStillHidden()
    }

    private func undoEverything() {
        NSApp.activate()
        guard UndoAlert.ask().runModal() == .alertFirstButtonReturn else { return }
        let failed = model.undoEverything()
        guard !failed.isEmpty else { return NSApp.terminate(nil) }
        // Stay open, so it can be tried again.
        _ = model.restartPartsIfBehind()
        Self.tell(String(localized: "Some settings couldn’t be undone"), UndoAlert.details(failed))
    }

    static func tellStillHidden() {
        tell(String(localized: "Some icons are still hidden"), String(localized: "Open Menu Hike again, or turn them on in System Settings › Menu Bar."))
    }

    static func tell(_ message: String, _ details: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = details
        NSApp.activate()
        alert.runModal()
    }

    /// An app that has just been asked to quit shouldn't be left closed, so give it a moment to open again.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !model.reopening.isEmpty else { return .terminateNow }
        Task {
            for _ in 0..<25 where !model.reopening.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func otherCopyOpened() { showSettings() }

    private func markClicked() {
        guard model.hasAccess, !model.applied.isEmpty else { return showSettings() }
        if model.setHiding(!model.isHiding) != .done { showSettings() }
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
