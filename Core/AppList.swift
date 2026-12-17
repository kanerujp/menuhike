import Foundation

/// One app in the list behind System Settings › Menu Bar › Menu Bar Controls.
struct MenuBarApp: Equatable {
    let id: String
    let isAllowed: Bool
    /// The programs that draw its icons, as the saved order names them. Often the app itself, sometimes a helper inside it.
    var owners: [String] = []
}

/// Reads and edits the list. Anything that doesn't look as expected gives nil, so nothing is ever written blind.
/// The stored form is a property list: an array that alternates location, record, location, record…
enum AppListCodec {
    static func apps(in data: Data) -> [MenuBarApp]? {
        guard let list = decode(data) else { return nil }
        var result: [MenuBarApp] = []
        for i in stride(from: 0, to: list.count, by: 2) {
            guard let id = bundleID(list[i]) else { continue }
            guard let record = list[i + 1] as? [String: Any], let on = record["isAllowed"] as? Bool else { return nil }
            let owners = (record["menuItemLocations"] as? [Any] ?? []).compactMap(owner)
            result.append(MenuBarApp(id: id, isAllowed: on, owners: owners.isEmpty ? [id] : owners))
        }
        return result
    }

    /// Sets the switches named in `changes` and leaves every other entry as it was.
    static func setting(_ changes: [String: Bool], in data: Data) -> Data? {
        guard var list = decode(data) else { return nil }
        for i in stride(from: 0, to: list.count, by: 2) {
            guard let id = bundleID(list[i]), let on = changes[id] else { continue }
            guard var record = list[i + 1] as? [String: Any], record["isAllowed"] is Bool else { return nil }
            record["isAllowed"] = on
            list[i + 1] = record
        }
        return try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
    }

    private static func decode(_ data: Data) -> [Any]? {
        guard let list = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any],
              list.count.isMultiple(of: 2) else { return nil }
        return list
    }

    /// Signed programs go by bundle ID, others by the name of their executable.
    private static func owner(_ location: Any) -> String? {
        if let id = bundleID(location) { return id }
        let binary = ((location as? [String: Any])?["adhocBinary"] as? [String: Any])?["_0"] as? [String: Any]
        return (binary?["relative"] as? String).flatMap(URL.init(string:))?.lastPathComponent
    }

    private static func bundleID(_ location: Any) -> String? {
        ((location as? [String: Any])?["bundle"] as? [String: Any])?["_0"] as? String
    }
}

protocol AppListStore {
    /// nil when the list can't be read, usually because the user hasn't chosen the file yet.
    func read() -> Data?
    func write(_ data: Data) -> Bool
}

struct SystemAppListStore: AppListStore {
    static let fileURL = URL(fileURLWithPath: NSHomeDirectory())
        .appending(path: "Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")
    private var domain: CFString { String(Self.fileURL.path.dropLast(".plist".count)) as CFString }
    private let key = "trackedApplications" as CFString

    func read() -> Data? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? Data
    }

    func write(_ data: Data) -> Bool {
        CFPreferencesSetAppValue(key, data as CFData, domain)
        return CFPreferencesAppSynchronize(domain)
    }
}
