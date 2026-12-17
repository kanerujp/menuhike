import Foundation

/// The space macOS adds around every menu bar icon. Each app reads it once, when it starts.
protocol SpacingStore {
    /// nil when nothing is set, which means the macOS standard.
    func read() -> Int?
    func write(_ value: Int?) -> Bool
}

enum Spacing {
    static let key = "NSStatusItemSpacing"
    /// What macOS uses when nothing is set.
    static let standard = 16

    static func current(_ store: SpacingStore) -> Int { store.read() ?? standard }

    /// The standard is stored as no value at all, so nothing is left behind.
    static func set(_ value: Int, in store: SpacingStore) -> Bool {
        guard store.write(value == standard ? nil : value) else { return false }
        if current(store) == value { return true }
        // A value set for every Mac of this user still shows through. Cover it.
        return store.write(value) && current(store) == value
    }
}

struct SystemSpacingStore: SpacingStore {
    private let key = Spacing.key as CFString

    func read() -> Int? {
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            if let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, host) as? NSNumber { return value.intValue }
        }
        return nil
    }

    func write(_ value: Int?) -> Bool {
        CFPreferencesSetValue(key, value as CFNumber?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}
