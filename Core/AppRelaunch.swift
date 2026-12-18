import AppKit

/// Quits an app the ordinary way and opens it again, so it reads the spacing anew. Never forces an app to quit.
enum AppRelaunch {
    enum Kind { case menuBarOnly, hasWindows, protected }

    /// The running programs that draw an app's icons, by the names `MenuBarApp.owners` uses.
    static func programs(for owners: [String]) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            owners.contains { $0 == app.bundleIdentifier || $0 == app.executableURL?.lastPathComponent }
        }
    }

    static func kind(of programs: [NSRunningApplication], app: URL) -> Kind {
        if guardsTheMac(app) { return .protected }
        return programs.contains { $0.activationPolicy == .regular } ? .hasWindows : .menuBarOnly
    }

    /// Security apps and VPNs: quitting one could leave the Mac unprotected or drop a connection.
    static func guardsTheMac(_ app: URL) -> Bool {
        let files = FileManager.default, contents = app.appending(path: "Contents")
        func list(_ folder: URL) -> [URL] { (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
        let bundles = [contents] + list(contents.appending(path: "Helpers")).map { $0.appending(path: "Contents") }
        return bundles.contains { bundle in
            !list(bundle.appending(path: "Library/SystemExtensions")).isEmpty || list(bundle.appending(path: "PlugIns")).contains { plugIn in
                let info = NSDictionary(contentsOf: plugIn.appending(path: "Contents/Info.plist"))
                let point = (info?["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String
                return point?.hasPrefix("com.apple.networkextension") == true
            }
        }
    }

    /// When a program started. `launchDate` is missing for many helpers, so this asks the kernel.
    nonisolated static func started(_ pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
    }

    /// The parts of macOS that draw its own icons (Wi-Fi, the clock, the input menu and others). They read the spacing
    /// when they start, and macOS starts them again at once, so they can simply be asked to quit. Control Center keeps
    /// the gaps between its own icons as they are; only the gaps next to other icons change.
    static let partsOfMacOS = ["ControlCenter", "TextInputMenuAgent"]

    static func restartPartsOfMacOS() {
        // By name, for this user only. Neither shows up as an ordinary running app.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = partsOfMacOS
        try? task.run()
    }

    enum Outcome { case reopened, stillOpen, notReopened }

    /// Waits long enough for the user to answer a "Save changes?" question. The app is reopened whenever it does quit.
    static func relaunch(_ program: NSRunningApplication, patience: Duration = .seconds(300)) async -> Outcome {
        guard let url = program.bundleURL else { return .stillOpen }
        let pid = program.processIdentifier, start = started(pid)
        func isRunning() -> Bool { !program.isTerminated && started(pid) == start }
        guard program.terminate() else { return .stillOpen }
        let clock = ContinuousClock(), end = clock.now + patience
        while isRunning() {
            guard clock.now < end else { return .stillOpen }
            try? await Task.sleep(for: .milliseconds(200))
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.addsToRecentItems = false
        // Right after quitting, macOS can still think the app is open, so try again once.
        for pause in [300, 1500] {
            try? await Task.sleep(for: .milliseconds(pause))
            if let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: options), app.processIdentifier != pid { return .reopened }
        }
        return .notReopened
    }
}
