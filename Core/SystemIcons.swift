import Foundation
import IOKit.ps

/// An icon macOS itself puts in the menu bar. These aren't in the list of apps, but nearly all of them share one kind of
/// setting, named after the module. The clock and Control Center have none.
enum SystemIcon: String, CaseIterable {
    case wifi, bluetooth, battery, focus, sound, display, screenMirroring, nowPlaying, airDrop, stageManager
    case keyboardBrightness, userSwitcher, hearing, accessibilityShortcuts, musicRecognition, inputMenu

    /// Stands for a setting that was never made, so macOS does what it usually does.
    static let unset = -1

    /// How it is named among the apps to hide. No app can have a colon in its ID.
    var id: String { "system:" + rawValue }
    /// Its name in Control Center. nil for the input menu, which is a small app with a setting of its own.
    var module: String? {
        switch self {
        case .wifi: "WiFi"
        case .focus: "FocusModes"
        case .inputMenu: nil
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
    /// Its name in the saved order of the menu bar.
    var place: String { module.map { "module:" + $0 } ?? "status:com.apple.TextInputMenuAgent::Item-0" }
    var hidden: Int { module == nil ? 0 : 8 }
    /// Always in the menu bar, not only while in use.
    var always: Int { module == nil ? 1 : 18 }
    /// What to go back to when the earlier value is lost.
    var usual: Int { self == .bluetooth ? 2 : module == nil ? 1 : Self.unset }

    /// Whether the value keeps it out of the menu bar.
    func isOff(_ value: Int) -> Bool { module == nil ? value == 0 : value == 8 || value == 24 }
    /// Without a setting, only these are sure to be in the menu bar.
    var isUsual: Bool { [.wifi, .battery, .focus].contains(self) }
}

protocol SystemIconStore {
    /// `SystemIcon.unset` when there is no value. nil when this Mac doesn't have the icon.
    func read(_ icon: SystemIcon) -> Int?
    func write(_ value: Int, for icon: SystemIcon) -> Bool
}

struct SystemIconSettings: SystemIconStore {
    private func place(_ icon: SystemIcon) -> (key: CFString, domain: CFString, host: CFString) {
        if let module = icon.module { (module as CFString, "com.apple.controlcenter" as CFString, kCFPreferencesCurrentHost) }
        else { ("visible" as CFString, "com.apple.TextInputMenu" as CFString, kCFPreferencesAnyHost) }
    }

    func read(_ icon: SystemIcon) -> Int? {
        if icon == .battery, !hasBattery { return nil }
        let p = place(icon)
        CFPreferencesSynchronize(p.domain, kCFPreferencesCurrentUser, p.host)
        guard let value = CFPreferencesCopyValue(p.key, p.domain, kCFPreferencesCurrentUser, p.host) else { return SystemIcon.unset }
        return (value as? NSNumber)?.intValue
    }

    private var hasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [Any] else { return false }
        return !list.isEmpty
    }

    func write(_ value: Int, for icon: SystemIcon) -> Bool {
        let p = place(icon), stored: CFPropertyList?
        if value == SystemIcon.unset { stored = nil } else if icon.module == nil { stored = (value != 0) as CFBoolean } else { stored = value as CFNumber }
        CFPreferencesSetValue(p.key, stored, p.domain, kCFPreferencesCurrentUser, p.host)
        return CFPreferencesSynchronize(p.domain, kCFPreferencesCurrentUser, p.host)
    }
}

/// Hides the icons of macOS, or shows ones that are off, and puts them back as they were. Like `HideController`, it writes down each one first.
final class SystemIconController {
    private let store: SystemIconStore
    private let journalURL: URL
    /// The earlier value of every icon Menu Hike has changed.
    private(set) var journal: [String: Int]
    private var isDamaged = false

    init(store: SystemIconStore, journalURL: URL, fallback: Set<String> = []) {
        self.store = store
        self.journalURL = journalURL
        let file = try? Data(contentsOf: journalURL)
        let saved = file.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) }
        let damaged = file != nil && saved == nil
        isDamaged = damaged
        let chosen = SystemIcon.allCases.filter { damaged && fallback.contains($0.id) }
        journal = saved ?? Dictionary(uniqueKeysWithValues: chosen.map { ($0.id, $0.usual) })
    }

    /// The icons to choose from, and whether the user has each one switched off.
    /// `places` is the saved order of the menu bar. An icon without a setting is listed only if it has been there before.
    func available(places: Set<String>) -> [(icon: SystemIcon, isOff: Bool)] {
        SystemIcon.allCases.compactMap { icon in
            guard let now = store.read(icon) else { return nil }
            let value = journal[icon.id] ?? now
            if value == SystemIcon.unset, !icon.isUsual, !places.contains(icon.place) { return nil }
            return (icon, icon.isOff(value))
        }
    }

    /// Hides exactly the system icons in `target`, shows the switched-off ones in `lending`, and puts back all others.
    func apply(hiding target: Set<String>, lending: Set<String> = []) throws {
        var failed = false
        func set(_ value: Int, _ icon: SystemIcon) -> Bool {
            if store.write(value, for: icon), store.read(icon) == value { return true }
            failed = true
            return false
        }
        for icon in SystemIcon.allCases {
            guard var now = store.read(icon) else { continue }
            if let earlier = journal[icon.id] {
                let isLent = icon.isOff(earlier)
                // Any other value means the user has changed it in System Settings since.
                let isOurs = now == (isLent ? icon.always : icon.hidden)
                if isOurs, (isLent ? lending : target).contains(icon.id) { continue }
                if isOurs { guard set(earlier, icon) else { continue }; now = earlier }
                try save(journal.filter { $0.key != icon.id })
            }
            let hides = target.contains(icon.id) && !icon.isOff(now), shows = lending.contains(icon.id) && icon.isOff(now)
            guard hides || shows else { continue }
            try save(journal.merging([icon.id: now]) { _, new in new })
            _ = set(hides ? icon.hidden : icon.always, icon)
        }
        if failed { throw HideError.notApplied }
    }

    private func save(_ values: [String: Int]) throws {
        guard values != journal || isDamaged else { return }
        do {
            try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(values).write(to: journalURL, options: .atomic)
        } catch { throw HideError.journalNotSaved }
        journal = values
        isDamaged = false
    }
}
