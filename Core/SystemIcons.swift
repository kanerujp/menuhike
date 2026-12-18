import Foundation
import IOKit.ps

/// An icon macOS itself puts in the menu bar. These aren't in the list of apps, but nearly all of them share one kind of
/// setting, named after the module. The clock and Control Center have none.
///
/// The known ones have a name and a picture. Any other module with such a setting is found in the settings themselves,
/// so an icon added by a later macOS is listed too.
struct SystemIcon: Hashable {
    /// The part of `id` after the colon. The known icons keep the names earlier versions saved.
    let key: String
    /// Its name in Control Center. nil for the input menu, which is a small app with a setting of its own.
    let module: String?

    private init(_ key: String, _ module: String?) { self.key = key; self.module = module }

    static let wifi = SystemIcon("wifi", "WiFi"), bluetooth = SystemIcon("bluetooth", "Bluetooth"), battery = SystemIcon("battery", "Battery")
    static let focus = SystemIcon("focus", "FocusModes"), sound = SystemIcon("sound", "Sound"), display = SystemIcon("display", "Display")
    static let screenMirroring = SystemIcon("screenMirroring", "ScreenMirroring"), nowPlaying = SystemIcon("nowPlaying", "NowPlaying")
    static let airDrop = SystemIcon("airDrop", "AirDrop"), stageManager = SystemIcon("stageManager", "StageManager")
    static let keyboardBrightness = SystemIcon("keyboardBrightness", "KeyboardBrightness"), userSwitcher = SystemIcon("userSwitcher", "UserSwitcher")
    static let hearing = SystemIcon("hearing", "Hearing"), accessibilityShortcuts = SystemIcon("accessibilityShortcuts", "AccessibilityShortcuts")
    static let musicRecognition = SystemIcon("musicRecognition", "MusicRecognition"), timeMachine = SystemIcon("timeMachine", "TimeMachine")
    static let weather = SystemIcon("weather", "Weather"), inputMenu = SystemIcon("inputMenu", nil)

    static let known: [SystemIcon] = [.wifi, .bluetooth, .battery, .focus, .sound, .display, .screenMirroring, .nowPlaying, .airDrop,
                                      .stageManager, .keyboardBrightness, .userSwitcher, .hearing, .accessibilityShortcuts,
                                      .musicRecognition, .timeMachine, .weather, .inputMenu]

    /// A module of Control Center, known or not.
    init(module: String) { self = Self.known.first { $0.module == module } ?? SystemIcon(module, module) }

    init?(id: String) {
        guard id.hasPrefix("system:") else { return nil }
        let key = String(id.dropFirst("system:".count))
        guard !key.isEmpty else { return nil }
        self = Self.known.first { $0.key == key } ?? SystemIcon(key, key)
    }

    /// Stands for a setting that was never made, so macOS does what it usually does.
    static let unset = -1
    /// The values that switch a module's icon. Any other value means the setting is about something else.
    static let iconValues: Set<Int> = [2, 8, 18, 24]

    /// How it is named among the apps to hide. No app can have a colon in its ID.
    var id: String { "system:" + key }
    /// Its name in the saved order of the menu bar.
    var place: String { module.map { "module:" + $0 } ?? "status:com.apple.TextInputMenuAgent::Item-0" }
    var hidden: Int { module == nil ? 0 : 8 }
    /// Always in the menu bar, not only while in use.
    var always: Int { module == nil ? 1 : 18 }

    /// Whether the value keeps it out of the menu bar.
    func isOff(_ value: Int) -> Bool { module == nil ? value == 0 : value == 8 || value == 24 }
    /// Without a setting, only these are sure to be in the menu bar.
    var isUsual: Bool { [.wifi, .battery, .focus].contains(self) }
}

protocol SystemIconStore {
    /// The modules of Control Center whose setting looks like an icon's.
    func foundModules() -> [String]
    /// `SystemIcon.unset` when there is no value. nil when this Mac doesn't have the icon.
    func read(_ icon: SystemIcon) -> Int?
    func write(_ value: Int, for icon: SystemIcon) -> Bool
}

extension SystemIconStore {
    func foundModules() -> [String] { [] }
}

struct SystemIconSettings: SystemIconStore {
    func foundModules() -> [String] {
        let domain = "com.apple.controlcenter" as CFString
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        guard let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? [String] else { return [] }
        return keys.filter { key in
            guard let value = CFPreferencesCopyValue(key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? NSNumber,
                  CFGetTypeID(value) == CFNumberGetTypeID() else { return false }
            return SystemIcon.iconValues.contains(value.intValue)
        }.sorted()
    }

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
    private let file: RecordFile<[String: Int]>
    /// The earlier value of every icon Menu Hike has changed.
    private(set) var journal: [String: Int]
    var lostRecord: Bool { file.isLost }
    func forgetLoss() { file.forgetLoss() }

    init(store: SystemIconStore, journalURL: URL) {
        self.store = store
        file = RecordFile(url: journalURL)
        let saved = file.read()
        journal = saved.value ?? [:]
    }

    /// The icons to choose from, and whether the user has each one switched off.
    /// `places` is the saved order of the menu bar. An icon without a setting is listed only if it has been there before.
    func available(places: Set<String>) -> [(icon: SystemIcon, isOff: Bool)] {
        icons.compactMap { icon in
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
        for icon in icons {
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

    /// The known icons, those found in the settings, and any Menu Hike has changed and not put back yet.
    private var icons: [SystemIcon] {
        var all = SystemIcon.known
        for icon in store.foundModules().map(SystemIcon.init(module:)) + journal.keys.sorted().compactMap(SystemIcon.init(id:)) where !all.contains(icon) {
            all.append(icon)
        }
        return all
    }

    private func save(_ values: [String: Int]) throws {
        guard values != journal else { return }
        try file.write(values)
        journal = values
    }
}
