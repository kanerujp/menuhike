import AppKit
import Observation
import ServiceManagement
import os

struct AppRow: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let isRunning: Bool
    /// Switched off in System Settings by the user. Shown only if the user also chose it here.
    let isOffInSystem: Bool
}

/// An open app whose icons can take a new spacing only by starting again.
struct SpacingRow: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let kind: AppRelaunch.Kind
    /// Started before the spacing last changed, so it still has an older one.
    let isBehind: Bool
}

private struct MainAppLogin: LoginItem {
    var isOn: Bool { [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }
    func turnOff() throws { try SMAppService.mainApp.unregister() }
}

@Observable
final class AppModel {
    private(set) var hasAccess = false
    private(set) var rows: [AppRow] = []
    private(set) var isHiding = false
    private(set) var applied: Set<String>
    /// The chosen apps that are off in System Settings. They show only while the hidden icons do.
    private var lendable: Set<String> = []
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

    /// Takes effect at once, like the same choice in System Settings.
    var look = Look.system {
        didSet {
            guard look != oldValue else { return }
            UserDefaults.standard.set(look.rawValue, forKey: Self.lookKey)
            onChange()
        }
    }
    /// Seconds until shown icons are hidden again, 0 for never.
    private(set) var autoHide = 0
    var draftAutoHide = 0
    /// macOS keeps this one. It can also be changed in System Settings, so it is read again whenever the window is used.
    private(set) var loginItem = SMAppService.Status.notRegistered
    private(set) var spacing = Spacing.standard
    var draftSpacing = Spacing.standard
    private(set) var spacers: [EmptyIcon] = []
    var draftSpacers: [EmptyIcon] = []
    private(set) var spacingRows: [SpacingRow] = []
    /// The apps to reopen with Apply.
    var reopens: Set<String> = []
    /// Asked to quit, and not open again yet.
    private(set) var reopening: Set<String> = []
    /// Didn't quit when asked. Some apps always refuse.
    private(set) var refused: Set<String> = []

    /// Set once the icons are going back for good, so nothing hides them again while the app ends.
    @ObservationIgnored private var isLeaving = false
    /// The parts of macOS still have the old spacing and need a restart.
    @ObservationIgnored private var partsAreBehind = false

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let controller: HideController?
    @ObservationIgnored private let system: SystemIconController?
    @ObservationIgnored private let order: OrderController?
    @ObservationIgnored private let spacingStore: SpacingStore?
    @ObservationIgnored private let log = Logger(subsystem: "jp.kaneru.menuhike", category: "hide")
    private static let key = "hiddenApps", statsKey = "shownStats", gathersKey = "gathersHidden", externalKey = "showsExternalAddress", spacingKey = "spacingChangedAt", lookKey = "look", spacersKey = "spacers", autoHideKey = "autoHideSeconds", lendableKey = "lendableApps"
    static let folder = URL.applicationSupportDirectory.appending(path: "MenuHike")

    var hasChanges: Bool { draft != applied || draftStats != stats || draftGathers != gathers || draftExternalAddress != showsExternalAddress || draftSpacing != spacing || draftSpacers != spacers || draftAutoHide != autoHide }

    init() {
        let seconds = UserDefaults.standard.integer(forKey: Self.autoHideKey)
        autoHide = IdleCountdown.choices.contains(seconds) ? seconds : 0
        look = UserDefaults.standard.string(forKey: Self.lookKey).flatMap(Look.init) ?? .system
        let store = SystemSpacingStore()
        spacingStore = store
        spacing = Spacing.current(store)
        draftSpacing = Spacing.current(store)
        let saved = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        order = OrderController(store: SystemItemOrderStore(), journalURL: Self.folder.appending(path: "order.json"))
        controller = HideController(store: SystemAppListStore(), journalURL: Self.folder.appending(path: "hidden.json"))
        system = SystemIconController(store: SystemIconSettings(), journalURL: Self.folder.appending(path: "system.json"))
        applied = saved
        draft = saved
        lendable = Set(UserDefaults.standard.stringArray(forKey: Self.lendableKey) ?? []).intersection(saved)
        let savedStats = Set((UserDefaults.standard.stringArray(forKey: Self.statsKey) ?? []).compactMap(StatKind.init))
        stats = savedStats
        draftStats = savedStats
        gathers = UserDefaults.standard.bool(forKey: Self.gathersKey)
        draftGathers = gathers
        showsExternalAddress = UserDefaults.standard.object(forKey: Self.externalKey) as? Bool ?? true
        draftExternalAddress = showsExternalAddress
        spacers = EmptyIcon.decode(UserDefaults.standard.array(forKey: Self.spacersKey) as? [[Int]] ?? [])
        draftSpacers = spacers
        draftAutoHide = autoHide
    }

    /// For rendering the window without touching the Mac's settings.
    init(sample rows: [AppRow], hidden: Set<String>, draft: Set<String>, stats: Set<StatKind> = [], spacing: (Int, Int, [SpacingRow]) = (16, 16, []), spacers: [EmptyIcon] = [], hasAccess: Bool) {
        controller = nil
        system = nil
        spacingStore = nil
        order = nil
        self.rows = rows; applied = hidden; self.draft = draft; self.stats = stats; draftStats = stats; self.hasAccess = hasAccess
        (self.spacing, draftSpacing, spacingRows) = spacing
        self.spacers = spacers; draftSpacers = spacers
        reopens = Set(spacingRows.filter { $0.kind == .menuBarOnly }.map(\.id))
    }

    func start() {
        reload()
        if lostRecord {
            // Show what is still known to be hidden, and change nothing else until the user has seen the message.
            if hasAccess { setHiding(false) }
            problem = Self.recordProblem
            return
        }
        guard hasAccess else { return }
        let gathered = !gathers || arrange(true)
        if setHiding(true) == .done, !gathered { problem = Self.orderProblem }
    }

    func readLoginItem() {
        guard controller != nil else { return }
        loginItem = SMAppService.mainApp.status
    }

    func setOpensAtLogin(_ on: Bool) {
        guard controller != nil else { return }
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.error("login item: \(error.localizedDescription, privacy: .public)")
            // Waiting for the user's approval also counts as an error, and the window explains that by itself.
            if SMAppService.mainApp.status != .requiresApproval { problem = String(localized: "The login setting couldn’t be changed.") }
        }
        readLoginItem()
        log.notice("login item status=\(self.loginItem.rawValue)")
    }

    func reload() {
        guard let controller else { return }
        readLoginItem()
        do {
            let apps = try controller.apps()
            hasAccess = true
            rows = (apps.compactMap { row($0, isOff: controller.lent.contains($0.id) || !$0.isAllowed && !controller.journal.contains($0.id)) } + (system?.available(places: order?.knownPlaces ?? []) ?? []).map { $0.icon.row(isOff: $0.isOff) })
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            readSpacing(apps)
        } catch HideError.noAccess {
            hasAccess = false
        } catch {
            // The file can be read, so asking for access again wouldn't help.
            hasAccess = true
            rows = []
            report(error)
        }
    }

    /// Shows every icon Menu Hike has hidden. For quitting, so it tries a few times and needs no window.
    func restore() -> Bool {
        guard let controller else { return true }
        isLeaving = true
        // Quitting puts the icons back even if a move couldn't be noted.
        _ = noteMoves()
        /// Each part is tried even if the other fails.
        func done(_ part: () throws -> Void) -> Bool {
            for attempt in 0..<3 {
                if attempt > 0 { Thread.sleep(forTimeInterval: 0.3) }
                do { try part(); return true } catch { log.error("restore: \(String(describing: error))") }
            }
            return false
        }
        let apps = !controller.hasChangedSomething || done { try controller.apply(hiding: []) }
        let icons = system.map { system in system.journal.isEmpty || done { try system.apply(hiding: []) } } ?? true
        log.notice("restored apps=\(apps) system=\(icons)")
        return apps && icons
    }

    /// Takes back the order, the spacing and the login setting, and returns what couldn't be undone. Quitting does the rest.
    func undoEverything() -> Set<UndoEverything.Part> {
        guard controller != nil else { return [] }
        let failed = UndoEverything.run(order: order, spacing: spacingStore, login: MainAppLogin())
        if !failed.contains(.order) {
            (gathers, draftGathers) = (false, false)
            UserDefaults.standard.set(false, forKey: Self.gathersKey)
        }
        if let spacingStore, Spacing.current(spacingStore) != spacing {
            spacing = Spacing.current(spacingStore)
            draftSpacing = spacing
            UserDefaults.standard.set(Date.now, forKey: Self.spacingKey)
            partsAreBehind = true
        }
        readLoginItem()
        log.notice("undone, failed=\(String(describing: failed), privacy: .public)")
        onChange()
        return failed
    }

    /// Gives the icons of macOS the spacing that was undone. Returns whether that was needed.
    func restartPartsIfBehind() -> Bool {
        guard partsAreBehind else { return false }
        partsAreBehind = false
        AppRelaunch.restartPartsOfMacOS()
        return true
    }

    /// `partly` when the apps were switched but an icon of macOS wasn't.
    enum Outcome { case done, partly, failed }

    @discardableResult
    func setHiding(_ hide: Bool) -> Outcome {
        guard let controller else { return .failed }
        guard !isLeaving else { return .done }
        guard noteMoves() else {
            // Hiding now would put a dragged icon back among the hidden ones and lose where the user put it.
            report(HideError.journalNotSaved)
            onChange()
            return .failed
        }
        var outcome = Outcome.done
        do {
            try controller.apply(hiding: hide ? applied : [], lending: hide ? [] : lendable)
            isHiding = hide
            problem = nil
            do { try system?.apply(hiding: hide ? applied : [], lending: hide ? [] : lendable) } catch { report(error); outcome = .partly }
            if !hide { order?.iconsShown() }
            log.notice("hiding=\(hide) count=\(controller.journal.count) system=\(self.system?.journal.count ?? 0)")
        } catch {
            if error as? HideError == .noAccess { hasAccess = false }
            report(error)
            onChange()
            return .failed
        }
        onChange()
        return outcome
    }

    var lostRecord: Bool { controller?.lostRecord == true || system?.lostRecord == true || order?.lostRecord == true }

    /// Call once the user has seen `recordProblem`. Until then it is shown at every launch.
    func forgetLostRecord() {
        controller?.forgetLoss()
        system?.forgetLoss()
        order?.forgetLoss()
    }

    private func noteMoves() -> Bool {
        do { try order?.noteMoves(); return true } catch {
            log.error("moves: \(String(describing: error))")
            return false
        }
    }

    /// Finds the open apps with icons, and which of them still have an older spacing.
    private func readSpacing(_ apps: [MenuBarApp]) {
        if let spacingStore {
            // It can also be changed outside Menu Hike. Keep what is being edited.
            let now = Spacing.current(spacingStore)
            if now != spacing {
                if draftSpacing == spacing { draftSpacing = now }
                spacing = now
                UserDefaults.standard.set(Date.now, forKey: Self.spacingKey)
                onChange()
            }
        }
        let changed = UserDefaults.standard.object(forKey: Self.spacingKey) as? Date
        let owners = Dictionary(apps.map { ($0.id, $0.owners) }) { first, _ in first }
        let known = Set(spacingRows.map(\.id))
        spacingRows = rows.filter { !$0.isOffInSystem }.compactMap { row in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: row.id) else { return nil }
            let programs = AppRelaunch.programs(for: owners[row.id] ?? [row.id])
            guard !programs.isEmpty else { return nil }
            let oldest = programs.compactMap { AppRelaunch.started($0.processIdentifier) }.min()
            return SpacingRow(id: row.id, name: row.name, icon: row.icon, kind: AppRelaunch.kind(of: programs, app: url),
                              isBehind: changed.map { change in oldest.map { $0 < change } ?? true } ?? false)
        }
        reopens.formUnion(spacingRows.filter { $0.kind == .menuBarOnly && !known.contains($0.id) }.map(\.id))
    }

    private func applySpacing() {
        guard let spacingStore, draftSpacing != spacing else { return }
        guard Spacing.set(draftSpacing, in: spacingStore) else {
            problem = String(localized: "The spacing couldn’t be changed.")
            return
        }
        spacing = draftSpacing
        UserDefaults.standard.set(Date.now, forKey: Self.spacingKey)
        log.notice("spacing=\(self.spacing)")
        onChange()
        AppRelaunch.restartPartsOfMacOS()
        let chosen = spacingRows.filter { reopens.contains($0.id) && $0.kind != .protected }.map(\.id)
        // An app with windows is chosen anew every time.
        reopens.subtract(spacingRows.filter { $0.kind == .hasWindows }.map(\.id))
        reload()
        chosen.forEach(reopen)
    }

    /// Quits one app the ordinary way and opens it again.
    func reopen(_ id: String) {
        guard let apps = try? controller?.apps(), let app = apps.first(where: { $0.id == id }), !reopening.contains(id) else { return }
        reopening.insert(id)
        refused.remove(id)
        // Only an app with windows may be asking the user something.
        let patience: Duration = spacingRows.first { $0.id == id }?.kind == .hasWindows ? .seconds(300) : .seconds(15)
        Task {
            var lost = false
            for program in AppRelaunch.programs(for: app.owners) {
                let outcome = await AppRelaunch.relaunch(program, patience: patience)
                log.notice("reopen \(id, privacy: .public): \(String(describing: outcome), privacy: .public)")
                if outcome == .notReopened { lost = true }
                if outcome == .stillOpen { refused.insert(id); reopens.remove(id) }
            }
            reopening.remove(id)
            let name = rows.first { $0.id == id }?.name ?? id
            reload()
            if lost { problem = String(localized: "\(name) didn’t open again. Open it yourself.") }
        }
    }

    // By ID, so a row that has just gone away is never read.
    func removeSpacer(_ id: Int) { draftSpacers.removeAll { $0.id == id } }

    func setWidth(_ width: Int, ofSpacer id: Int) {
        guard let n = draftSpacers.firstIndex(where: { $0.id == id }) else { return }
        draftSpacers[n].width = width
    }

    func discardDraft() { draftSpacing = spacing; draftSpacers = spacers; draftAutoHide = autoHide; draft = applied; draftStats = stats; draftGathers = gathers; draftExternalAddress = showsExternalAddress }

    func applyDraft() {
        problem = nil
        defer { applySpacing() }
        if draftAutoHide != autoHide {
            autoHide = draftAutoHide
            UserDefaults.standard.set(autoHide, forKey: Self.autoHideKey)
            onChange()
        }
        if draftSpacers != spacers {
            for new in draftSpacers where !spacers.contains(where: { $0.id == new.id }) { order?.place(EmptyIconItems.name(new.id)) }
            spacers = draftSpacers
            UserDefaults.standard.set(EmptyIcon.encode(spacers), forKey: Self.spacersKey)
            onChange()
        }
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
        let previous = applied, previousLendable = lendable
        applied = draft
        lendable = applied.intersection(rows.filter(\.isOffInSystem).map(\.id))
        let wanted = draftGathers, gathered = (wanted || gathers) ? arrange(wanted) : true
        if gathered { gathers = wanted; UserDefaults.standard.set(gathers, forKey: Self.gathersKey) } else { draftGathers = gathers }
        let outcome = setHiding(true)
        if outcome != .failed {
            // Kept even if an icon of macOS refused, so the next click tries it again.
            UserDefaults.standard.set(applied.sorted(), forKey: Self.key)
            UserDefaults.standard.set(lendable.sorted(), forKey: Self.lendableKey)
            if !gathered, outcome == .done { problem = Self.orderProblem }
        } else {
            applied = previous
            lendable = previousLendable
            if gathers { _ = arrange(true) }
        }
        reload()
    }

    private static let orderProblem = String(localized: "The icons couldn’t be rearranged. You can move them yourself by holding ⌘ and dragging.")

    static let recordProblem = String(localized: "The record of what Menu Hike changed is damaged, so some icons may not come back by themselves. Turn them on in System Settings › Menu Bar, and move them by holding ⌘ and dragging.")

    private func arrange(_ on: Bool) -> Bool {
        guard noteMoves() else { return false }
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
        panel.message = String(localized: "“\(file.lastPathComponent)” is already selected. Just click Allow.")
        panel.prompt = String(localized: "Allow")
        // Pointing at the file itself, not its folder, selects it.
        panel.directoryURL = file
        let only = OnlyFile(file)
        panel.delegate = only
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        guard withExtendedLifetime(only, { panel.runModal() }) == .OK, let chosen = panel.url else { return false }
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

    private func row(_ app: MenuBarApp, isOff: Bool) -> AppRow? {
        guard app.id != Bundle.main.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return AppRow(id: app.id,
                      name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                      icon: NSWorkspace.shared.icon(forFile: url.path),
                      isRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: app.id).isEmpty,
                      isOffInSystem: isOff)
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

/// Lets an open panel offer one file and nothing else.
private final class OnlyFile: NSObject, NSOpenSavePanelDelegate {
    private let path: String
    init(_ file: URL) { path = file.standardizedFileURL.path }
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool { url.standardizedFileURL.path == path }
}
