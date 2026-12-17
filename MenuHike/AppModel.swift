import AppKit
import Observation
import os

struct AppRow: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let isRunning: Bool
    /// Switched off in System Settings by the user, so not ours to show or hide.
    let isOffInSystem: Bool
}

@Observable
final class AppModel {
    private(set) var hasAccess = false
    private(set) var rows: [AppRow] = []
    private(set) var isHiding = false
    private(set) var applied: Set<String>
    /// What the settings window shows. Takes effect with Apply.
    var draft: Set<String>
    var problem: String?
    private(set) var stats: Set<StatKind>
    var draftStats: Set<StatKind>
    /// Whether the hidden icons are kept together, just left of the mark.
    private(set) var gathers = false
    var draftGathers = false
    private(set) var showsExternalAddress = true
    var draftExternalAddress = true

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let controller: HideController?
    @ObservationIgnored private let order: OrderController?
    @ObservationIgnored private let log = Logger(subsystem: "jp.kaneru.menuhike", category: "hide")
    private static let key = "hiddenApps", statsKey = "shownStats", gathersKey = "gathersHidden", externalKey = "showsExternalAddress"
    static let folder = URL.applicationSupportDirectory.appending(path: "MenuHike")

    var hasChanges: Bool { draft != applied || draftStats != stats || draftGathers != gathers || draftExternalAddress != showsExternalAddress }

    init() {
        order = OrderController(store: SystemItemOrderStore(), journalURL: Self.folder.appending(path: "order.json"))
        controller = HideController(store: SystemAppListStore(), journalURL: Self.folder.appending(path: "hidden.json"))
        let saved = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        applied = saved
        draft = saved
        let savedStats = Set((UserDefaults.standard.stringArray(forKey: Self.statsKey) ?? []).compactMap(StatKind.init))
        stats = savedStats
        draftStats = savedStats
        gathers = UserDefaults.standard.bool(forKey: Self.gathersKey)
        draftGathers = gathers
        showsExternalAddress = UserDefaults.standard.object(forKey: Self.externalKey) as? Bool ?? true
        draftExternalAddress = showsExternalAddress
    }

    /// For rendering the window without touching the Mac's settings.
    init(sample rows: [AppRow], hidden: Set<String>, draft: Set<String>, stats: Set<StatKind> = [], hasAccess: Bool) {
        controller = nil
        order = nil
        self.rows = rows; applied = hidden; self.draft = draft; self.stats = stats; draftStats = stats; self.hasAccess = hasAccess
    }

    func start() {
        reload()
        guard hasAccess else { return }
        let gathered = !gathers || arrange(true)
        if setHiding(true), !gathered { problem = Self.orderProblem }
    }

    func reload() {
        guard let controller else { return }
        do {
            let apps = try controller.apps()
            hasAccess = true
            rows = apps.compactMap { row($0, hiddenByUs: controller.journal.contains($0.id)) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch HideError.noAccess {
            hasAccess = false
        } catch { report(error) }
    }

    func toggle() { setHiding(!isHiding) }

    @discardableResult
    func setHiding(_ hide: Bool) -> Bool {
        guard let controller else { return false }
        do {
            try controller.apply(hiding: hide ? applied : [])
            isHiding = hide
            problem = nil
            log.notice("hiding=\(hide) count=\(controller.journal.count)")
        } catch {
            if error as? HideError == .noAccess { hasAccess = false }
            report(error)
            onChange()
            return false
        }
        onChange()
        return true
    }

    func discardDraft() { draft = applied; draftStats = stats; draftGathers = gathers; draftExternalAddress = showsExternalAddress }

    func applyDraft() {
        if draftStats != stats || draftExternalAddress != showsExternalAddress {
            stats = draftStats
            showsExternalAddress = draftExternalAddress
            UserDefaults.standard.set(showsExternalAddress, forKey: Self.externalKey)
            UserDefaults.standard.set(stats.map(\.rawValue).sorted(), forKey: Self.statsKey)
            onChange()
        }
        guard draft != applied || draftGathers != gathers else { return }
        // The order file is asked for only when it is first needed.
        if draftGathers, order?.hasAccess == false, !chooseFile(SystemItemOrderStore.fileURL, copyAs: "menubar") {
            draftGathers = gathers
            return
        }
        let previous = applied
        applied = draft
        let wanted = draftGathers, gathered = (wanted || gathers) ? arrange(wanted) : true
        if gathered { gathers = wanted; UserDefaults.standard.set(gathers, forKey: Self.gathersKey) } else { draftGathers = gathers }
        if setHiding(true) {
            UserDefaults.standard.set(applied.sorted(), forKey: Self.key)
            if !gathered { problem = Self.orderProblem }
        } else {
            applied = previous
            if gathers { _ = arrange(true) }
        }
        reload()
    }

    private static let orderProblem = String(localized: "The icons couldn’t be rearranged. You can move them yourself by holding ⌘ and dragging.")

    private func arrange(_ on: Bool) -> Bool {
        do {
            let owners = Dictionary((try? controller?.apps())?.map { ($0.id, $0.owners) } ?? []) { first, _ in first }
            if on { try order?.arrange(hidden: applied, owners: owners) } else { try order?.restore() }
            log.notice("arranged=\(on) moved=\(self.order?.movedItems.count ?? 0)")
            return true
        } catch {
            log.error("order: \(String(describing: error))")
            return false
        }
    }

    func requestAccess() {
        guard chooseFile(SystemAppListStore.fileURL, copyAs: "controlcenter") else { return }
        reload()
        if hasAccess { setHiding(true) } else { problem = String(localized: "The file couldn’t be read. Choose it again.") }
    }

    /// Asks the user to choose one protected file, and keeps a copy of it first.
    private func chooseFile(_ file: URL, copyAs name: String) -> Bool {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Select “\(file.lastPathComponent)”, then click Allow")
        panel.prompt = String(localized: "Allow")
        panel.directoryURL = file.deletingLastPathComponent()
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let chosen = panel.url else { return false }
        guard chosen.standardizedFileURL.path == file.path else {
            problem = String(localized: "That’s a different file. Choose “\(file.lastPathComponent)”.")
            return false
        }
        do { try backUp(chosen, as: name) } catch {
            problem = String(localized: "Stopped, because a backup copy couldn’t be saved.")
            log.error("backup: \(error.localizedDescription)")
            return false
        }
        problem = nil
        return true
    }

    private func backUp(_ file: URL, as name: String) throws {
        let folder = Self.folder.appending(path: "Backups"), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", timeZone: .current, calendar: .init(identifier: .gregorian)))
        try Data(contentsOf: file).write(to: folder.appending(path: "\(name)-\(stamp).plist"))
    }

    private func row(_ app: MenuBarApp, hiddenByUs: Bool) -> AppRow? {
        guard app.id != Bundle.main.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return AppRow(id: app.id,
                      name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                      icon: NSWorkspace.shared.icon(forFile: url.path),
                      isRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: app.id).isEmpty,
                      isOffInSystem: !app.isAllowed && !hiddenByUs)
    }

    private func report(_ error: Error) {
        log.error("\(String(describing: error))")
        problem = switch error as? HideError {
        case .noAccess: String(localized: "The settings file can’t be read. Allow access again.")
        case .unknownFormat: String(localized: "macOS seems to store this setting differently now. To be safe, nothing was changed.")
        case .journalNotSaved: String(localized: "Nothing was changed, because Menu Hike couldn’t save its record.")
        case .listKeepsChanging, .notApplied, nil: String(localized: "The icons couldn’t be switched. Wait a moment, then try again.")
        }
    }
}
