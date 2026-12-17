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
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
