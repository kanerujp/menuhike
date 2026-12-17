import Foundation

enum HideError: Error, Equatable {
    case noAccess, unknownFormat, listKeepsChanging, notApplied, journalNotSaved
}

/// Turns menu bar switches off and back on.
///
/// The switches belong to macOS and stay off if Menu Hike goes away, so every app is written to the
/// journal before its switch is touched. Only apps in the journal are ever switched back on: an app
/// the user turned off in System Settings is not ours to show.
final class HideController {
    private let store: AppListStore
    private let journalURL: URL
    /// Apps whose switch Menu Hike turned off.
    private(set) var journal: Set<String>
    private var isDamaged = false

    /// `fallback` stands in for a journal that exists but can't be understood. Otherwise its apps would stay hidden for good.
    init(store: AppListStore, journalURL: URL, fallback: Set<String> = []) {
        self.store = store
        self.journalURL = journalURL
        let file = try? Data(contentsOf: journalURL)
        let saved = file.flatMap { try? JSONDecoder().decode([String].self, from: $0) }
        isDamaged = file != nil && saved == nil
        journal = saved.map(Set.init) ?? (isDamaged ? fallback : [])
    }

    func apps() throws -> [MenuBarApp] {
        guard let data = store.read() else { throw HideError.noAccess }
        guard let apps = AppListCodec.apps(in: data) else { throw HideError.unknownFormat }
        return apps
    }

    /// Hides exactly `target`, and shows every other app Menu Hike had hidden. An empty set shows them all.
    func apply(hiding target: Set<String>) throws {
        // Another program can change the list between our read and write, so check again just before writing.
        for _ in 0..<3 {
            guard let before = store.read() else { throw HideError.noAccess }
            guard let apps = AppListCodec.apps(in: before) else { throw HideError.unknownFormat }

            let visible = Set(apps.filter(\.isAllowed).map(\.id)), listed = Set(apps.map(\.id))
            let turnOff = target.intersection(visible)
            let turnOn = journal.subtracting(target).intersection(listed).subtracting(visible)
            // An app can drop out of the list for a while. Remember it, so it is shown when it comes back.
            let finished = journal.intersection(target).union(turnOff).union(journal.subtracting(listed))

            if !turnOff.isEmpty || !turnOn.isEmpty {
                var changes: [String: Bool] = [:]
                turnOff.forEach { changes[$0] = false }
                turnOn.forEach { changes[$0] = true }
                guard let after = AppListCodec.setting(changes, in: before) else { throw HideError.unknownFormat }

                try save(journal.union(turnOff))
                guard store.read() == before else { continue }
                guard store.write(after) else { throw HideError.notApplied }
                guard let now = store.read().flatMap(AppListCodec.apps),
                      now.allSatisfy({ changes[$0.id] == nil || changes[$0.id] == $0.isAllowed })
                else { throw HideError.notApplied }
            }
            try save(finished)
            return
        }
        throw HideError.listKeepsChanging
    }

    private func save(_ ids: Set<String>) throws {
        guard ids != journal || isDamaged else { return }
        do {
            try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(ids.sorted()).write(to: journalURL, options: .atomic)
        } catch { throw HideError.journalNotSaved }
        journal = ids
        isDamaged = false
    }
}
