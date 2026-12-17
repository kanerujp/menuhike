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
    /// What the settings window shows. Takes effect with 反映.
    var draft: Set<String>
    var problem: String?

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let controller: HideController?
    @ObservationIgnored private let log = Logger(subsystem: "jp.kaneru.menuhike", category: "hide")
    private static let key = "hiddenApps"
    static let folder = URL.applicationSupportDirectory.appending(path: "MenuHike")

    var hasChanges: Bool { draft != applied }

    init() {
        controller = HideController(store: SystemAppListStore(), journalURL: Self.folder.appending(path: "hidden.json"))
        let saved = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        applied = saved
        draft = saved
    }

    /// For rendering the window without touching the Mac's settings.
    init(sample rows: [AppRow], hidden: Set<String>, draft: Set<String>, hasAccess: Bool) {
        controller = nil
        self.rows = rows; applied = hidden; self.draft = draft; self.hasAccess = hasAccess
    }

    func start() {
        reload()
        if hasAccess { setHiding(true) }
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

    func applyDraft() {
        let previous = applied
        applied = draft
        if setHiding(true) {
            UserDefaults.standard.set(applied.sorted(), forKey: Self.key)
        } else {
            applied = previous
        }
        reload()
    }

    /// Asks the user to choose the one file that holds the switches, and keeps a copy of it first.
    func requestAccess() {
        let file = SystemAppListStore.fileURL
        let panel = NSOpenPanel()
        panel.message = "「\(file.lastPathComponent)」を選んで「許可」を押してください"
        panel.prompt = "許可"
        panel.directoryURL = file.deletingLastPathComponent()
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        guard chosen.standardizedFileURL.path == file.path else {
            problem = "違うファイルが選ばれました。「\(file.lastPathComponent)」を選んでください。"
            return
        }
        do { try backUp(chosen) } catch {
            problem = "控えを保存できなかったので、中止しました。"
            log.error("backup: \(error.localizedDescription)")
            return
        }
        reload()
        if hasAccess { setHiding(true) } else { problem = "ファイルを読めませんでした。もう一度選んでください。" }
    }

    private func backUp(_ file: URL) throws {
        let folder = Self.folder.appending(path: "Backups"), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", timeZone: .current, calendar: .init(identifier: .gregorian)))
        try Data(contentsOf: file).write(to: folder.appending(path: "controlcenter-\(stamp).plist"))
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
        case .noAccess: "設定ファイルを読めません。もう一度、許可してください。"
        case .unknownFormat: "macOSの設定の形が変わったようです。安全のため、何も変えていません。"
        case .journalNotSaved: "記録を保存できなかったので、何も変えていません。"
        case .listKeepsChanging, .notApplied, nil: "切り替えられませんでした。少し待って、もう一度試してください。"
        }
    }
}
