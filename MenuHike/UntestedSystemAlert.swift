import AppKit

/// Asks before anything is changed on a version of macOS that Menu Hike hasn't been tried with.
enum UntestedSystemAlert {
    private static let key = "acceptedSystem"

    /// Whether to go on. Asks once for each version that gets a yes.
    static func allows(_ version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        guard TestedSystem.needsAsking(version, accepted: UserDefaults.standard.string(forKey: key)) else { return true }
        NSApp.activate()
        guard make(version).runModal() == .alertSecondButtonReturn else { return false }
        UserDefaults.standard.set(TestedSystem.name(version), forKey: key)
        return true
    }

    static func make(_ version: OperatingSystemVersion) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Menu Hike hasn’t been tested with macOS \(TestedSystem.name(version))")
        alert.informativeText = String(localized: "It was last tested with macOS \(TestedSystem.name(TestedSystem.tested)). If icons stay hidden, you can turn them on in System Settings › Menu Bar.")
        // The first button is the one Return presses, so it is the careful choice.
        alert.addButton(withTitle: String(localized: "Quit Without Changes"))
        alert.addButton(withTitle: String(localized: "Use Anyway"))
        return alert
    }
}
