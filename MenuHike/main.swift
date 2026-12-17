import AppKit

#if DEBUG
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--render-settings" {
    SettingsPreview.render(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    exit(0)
}
#endif

// Menu Hike's own icons get their space from `NSStatusItem.fit`, so it can change without a restart.
UserDefaults.standard.set(0, forKey: Spacing.key)

let app = NSApplication.shared

// The list of apps is nobody else's business on a shared Mac.
try? FileManager.default.createDirectory(at: AppModel.folder, withIntermediateDirectories: true)
try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: AppModel.folder.path)
guard OnlyCopy.claim(AppModel.folder.appending(path: "running.lock")) else {
    DistributedNotificationCenter.default().postNotificationName(AppDelegate.showSettings, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}
if CommandLine.arguments.contains(CrashWatch.restoreOnly) {
    let model = AppModel()
    if model.restore(), !model.lostRecord { exit(0) }
    app.setActivationPolicy(.accessory)
    AppDelegate.tellStillHidden()
    exit(1)
}
if CommandLine.arguments.contains(CrashWatch.reopened) {
    let key = "crashes", crashes = CrashLimit.adding(.now, to: UserDefaults.standard.array(forKey: key) as? [Date] ?? [])
    UserDefaults.standard.set(crashes, forKey: key)
    if CrashLimit.isReached(crashes) {
        UserDefaults.standard.removeObject(forKey: key)
        let model = AppModel(), restored = model.restore() && !model.lostRecord
        let alert = NSAlert()
        alert.messageText = String(localized: "Menu Hike keeps quitting unexpectedly")
        alert.informativeText = restored ? String(localized: "It won’t open by itself for now. Your hidden icons are showing again.")
            : String(localized: "It won’t open by itself for now. Some icons are still hidden. You can turn them on in System Settings › Menu Bar.")
        app.setActivationPolicy(.accessory)
        app.activate()
        alert.runModal()
        exit(0)
    }
}
CrashWatch.start()

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
