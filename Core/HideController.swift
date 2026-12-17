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
    private let journalURL: URL, lentURL: URL
    /// Apps whose switch Menu Hike turned off.
    private(set) var journal: Set<String>
    private var isDamaged = false
    /// Apps the user had switched off that Menu Hike is showing for now. These go back to off.
    private(set) var lent: Set<String>
    var hasChangedSomething: Bool { !journal.isEmpty || !lent.isEmpty }

    /// `fallback` stands in for a journal that exists but can't be understood. Otherwise its apps would stay hidden for good.
    init(store: AppListStore, journalURL: URL, fallback: Set<String> = []) {
        self.store = store
        self.journalURL = journalURL
        lentURL = journalURL.deletingLastPathComponent().appending(path: "lent.json")
        lent = Set((try? Data(contentsOf: lentURL)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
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
    /// Also shows the apps in `lending`, although the user switched them off, until a call that leaves them out.
    func apply(hiding target: Set<String>, lending: Set<String> = []) throws {
        // Another program can change the list between our read and write, so check again just before writing.
        for _ in 0..<3 {
            guard let before = store.read() else { throw HideError.noAccess }
            guard let apps = AppListCodec.apps(in: before) else { throw HideError.unknownFormat }

            let visible = Set(apps.filter(\.isAllowed).map(\.id)), listed = Set(apps.map(\.id))
            let newlyHidden = target.intersection(visible).subtracting(lent)
            let newlyLent = lending.intersection(listed).subtracting(visible).subtracting(journal)
            let turnOff = newlyHidden.union(target.union(lent.subtracting(lending)).intersection(visible))
            let turnOn = journal.subtracting(target).intersection(listed).subtracting(visible).union(newlyLent)
            // An app can drop out of the list for a while. Remember it, so it is shown when it comes back.
            let finished = journal.intersection(target).union(newlyHidden).union(journal.subtracting(listed))
            let finishedLent = lent.intersection(lending).union(newlyLent).union(lent.subtracting(listed))

            if !turnOff.isEmpty || !turnOn.isEmpty {
                var changes: [String: Bool] = [:]
                turnOff.forEach { changes[$0] = false }
                turnOn.forEach { changes[$0] = true }
                guard let after = AppListCodec.setting(changes, in: before) else { throw HideError.unknownFormat }

                try save(journal.union(newlyHidden))
                try saveLent(lent.union(newlyLent))
                guard store.read() == before else { continue }
                guard store.write(after) else { throw HideError.notApplied }
                guard let now = store.read().flatMap(AppListCodec.apps),
                      now.allSatisfy({ changes[$0.id] == nil || changes[$0.id] == $0.isAllowed })
                else { throw HideError.notApplied }
            }
            try save(finished)
            try saveLent(finishedLent)
            return
        }
        throw HideError.listKeepsChanging
    }

    private func save(_ ids: Set<String>) throws {
        guard ids != journal || isDamaged else { return }
        try write(ids, to: journalURL)
        journal = ids
        isDamaged = false
    }

    private func saveLent(_ ids: Set<String>) throws {
        guard ids != lent else { return }
        try write(ids, to: lentURL)
        lent = ids
    }

    private func write(_ ids: Set<String>, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(ids.sorted()).write(to: url, options: .atomic)
        } catch { throw HideError.journalNotSaved }
    }
}
