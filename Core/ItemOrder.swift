import Foundation

/// The saved order of the menu bar: each item's distance from the right edge, so a larger number is further left.
protocol ItemOrderStore {
    /// nil when the order can't be read, usually because the user hasn't chosen the file yet.
    func read() -> [String: Double]?
    /// Changes only the named items. nil removes an item's entry.
    func write(_ changes: [String: Double?]) -> Bool
}

struct SystemItemOrderStore: ItemOrderStore {
    static let fileURL = URL(fileURLWithPath: NSHomeDirectory())
        .appending(path: "Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")
    private var domain: CFString { String(Self.fileURL.path.dropLast(".plist".count)) as CFString }
    private let key = "TrailingItemPreferredPositions" as CFString

    private func table() -> [String: Any]? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [String: Any]
    }

    func read() -> [String: Double]? { table()?.compactMapValues { $0 as? Double } }

    func write(_ changes: [String: Double?]) -> Bool {
        // Read again right before writing, so a move made meanwhile isn't lost.
        guard var now = table() else { return false }
        for (item, place) in changes { if let place { now[item] = place } else { now.removeValue(forKey: item) } }
        CFPreferencesSetAppValue(key, now as CFDictionary, domain)
        return CFPreferencesAppSynchronize(domain)
    }
}

enum OrderError: Error, Equatable { case noAccess, notApplied }

/// Keeps the mark to the left of everything that stays visible, and the hidden icons to the left of the mark.
/// Showing them then never pushes the mark aside.
///
/// Where each moved item came from is written down first, so it can go back when it is no longer hidden.
final class OrderController {
    static let markSuffix = "::MenuHikeMark"
    private static let gap = 20.0

    private struct Origin: Codable, Equatable {
        var place: Double?
    }
    private let store: ItemOrderStore
    private let file: RecordFile<[String: Origin]>
    var lostRecord: Bool { file.isLost }
    func forgetLoss() { file.forgetLoss() }
    /// Where everything was when the hidden icons were last shown. nil while they are hidden.
    private var whenShown: [String: Double]?
    private var journal: [String: Origin]
    var movedItems: Set<String> { Set(journal.keys) }

    init(store: ItemOrderStore, journalURL: URL) {
        self.store = store
        file = RecordFile(url: journalURL)
        let saved = file.read()
        journal = saved.value ?? [:]
    }

    var hasAccess: Bool { store.read() != nil }
    var knownPlaces: Set<String> { Set((store.read() ?? [:]).keys) }

    /// Places the mark and the icons of the apps in `hidden`, and puts back any other item moved earlier.
    /// `owners` names the programs that draw an app's icons, when that isn't the app itself.
    func arrange(hidden: Set<String>, owners: [String: [String]] = [:]) throws {
        guard var places = store.read() else { throw OrderError.noAccess }
        let mark = places.keys.first { $0.hasSuffix(Self.markSuffix) } ?? "status:MenuHike" + Self.markSuffix
        var items: [String] = []
        for app in hidden.sorted() {
            // An icon of macOS has one fixed name.
            if let icon = SystemIcon.allCases.first(where: { $0.id == app }) { items.append(icon.place); continue }
            let names = owners[app] ?? [app]
            let own = places.keys.filter { key in names.contains { key.hasPrefix("status:\($0)::") } }
            // An app never moved by hand may have no entry yet. Item-0 is the name macOS gives an unnamed first icon.
            items += own.isEmpty ? names.map { "status:\($0)::Item-0" } : own
        }

        var changes: [String: Double?] = [:]
        for (item, origin) in journal where item != mark && !items.contains(item) {
            changes[item] = .some(origin.place)
            places[item] = origin.place
        }
        let edge = places.filter { $0.key != mark && !items.contains($0.key) }.values.max() ?? 0
        let inPlace = places[mark].map { m in m > edge && items.allSatisfy { (places[$0] ?? -1) > m } } ?? false
        if !inPlace {
            // Rightmost first, keeping the order the hidden icons already had.
            items.sort { (places[$0] ?? .infinity, $0) < (places[$1] ?? .infinity, $1) }
            for (n, item) in ([mark] + items).enumerated() { changes[item] = .some(edge + Self.gap * Double(n + 1)) }
        }
        var next = journal.filter { $0.key == mark || items.contains($0.key) }
        for item in [mark] + items where next[item] == nil { next[item] = Origin(place: places[item]) }
        try apply(changes, then: next)
    }

    /// Puts a new item of ours just to the right of the mark, unless it already has a place.
    /// Left alone, macOS would put it at the far left, among the hidden icons.
    func place(_ name: String) {
        guard let places = store.read(), let mark = places.first(where: { $0.key.hasSuffix(Self.markSuffix) }) else { return }
        let item = mark.key.dropLast(Self.markSuffix.count) + "::" + name
        guard places[item] == nil else { return }
        let neighbour = places.values.filter { $0 < mark.value }.max() ?? 0
        _ = store.write([item: .some((mark.value + neighbour) / 2)])
    }

    /// Puts every moved item back where it was.
    func restore() throws {
        guard !journal.isEmpty else { return }
        try apply(journal.mapValues(\.place), then: [:])
    }

    /// Call when the hidden icons have just been shown. Only from now until they are hidden can the user drag them.
    func iconsShown() { whenShown = store.read() }

    /// Call before they are hidden or rearranged. An icon dragged to the right of the mark meanwhile goes back there from
    /// now on. Comparing with the moment they were shown matters: macOS measures visible icons again but not hidden ones,
    /// so the numbers of hidden icons can fall behind the mark without anyone moving anything.
    /// If the record can't be saved, nothing is forgotten, so the next call tries again.
    func noteMoves() throws {
        guard let before = whenShown else { return }
        guard let now = store.read() else { return }
        let moved = Self.movedAcrossMark(before: before, now: now).filter { journal[$0] != nil }
        if !moved.isEmpty { try save(journal.merging(moved.map { ($0, Origin(place: now[$0])) }) { _, new in new }) }
        whenShown = nil
    }

    /// The items that went from the left of the mark to its right, because they were dragged and not the mark.
    static func movedAcrossMark(before: [String: Double], now: [String: Double]) -> Set<String> {
        guard let mark = now.keys.first(where: { $0.hasSuffix(markSuffix) }),
              let markThen = before[mark], let markNow = now[mark] else { return [] }
        let others = Set(before.keys).intersection(now.keys).subtracting([mark])
        return Set(others.filter { item in
            guard let then = before[item], let place = now[item], then > markThen, place < markNow else { return false }
            // It changed places with something other than the mark, so it was dragged.
            let passedAnother = others.contains { other in
                other != item && (then > before[other]!) != (place > now[other]!)
            }
            // It only changed places with the mark: whichever moved further was dragged.
            return passedAnother || abs(place - then) > abs(markNow - markThen)
        })
    }

    private func apply(_ changes: [String: Double?], then next: [String: Origin]) throws {
        if !changes.isEmpty {
            try save(journal.merging(next) { old, _ in old })
            guard store.write(changes) else { throw OrderError.notApplied }
            guard let now = store.read(), changes.allSatisfy({ now[$0.key] == $0.value }) else { throw OrderError.notApplied }
        }
        try save(next)
    }

    private func save(_ origins: [String: Origin]) throws {
        try file.write(origins)
        journal = origins
    }
}
