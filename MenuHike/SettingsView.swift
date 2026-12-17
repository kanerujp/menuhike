import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    private var usable: [AppRow] { model.rows.filter { !$0.isOffInSystem } }
    private var off: [AppRow] { model.rows.filter(\.isOffInSystem) }

    var body: some View {
        VStack(spacing: 0) {
            if model.hasAccess { zones } else { access }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
            if model.hasAccess { footer }
        }
        .frame(minWidth: 460, minHeight: 420)
    }

    private var access: some View {
        VStack(spacing: 14) {
            Text("最初に、ファイルを1つだけ許可してください").font(.title3.bold())
            Text("メニューバーのアイコンを出し入れするために、macOSの設定ファイルを1つ使います。変えるのは、あとで選ぶアプリの表示スイッチだけです。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("ファイルを選ぶ…") { model.requestAccess() }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var zones: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                zone("いつも出す", rows: usable.filter { !model.draft.contains($0.id) }, hides: false)
                zone("ふだんは隠す", rows: usable.filter { model.draft.contains($0.id) }, hides: true)
                if !off.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("システム設定でオフ").font(.headline)
                        Text(off.map(\.name).joined(separator: "、")).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
    }

    private func zone(_ title: String, rows: [AppRow], hides: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Group {
                if rows.isEmpty {
                    Text(hides ? "隠したいアイコンを、上からクリックかドラッグで入れてください" : "すべて隠します")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 84)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 4)], spacing: 4) {
                        ForEach(rows) { tile($0, hides: hides) }
                    }
                    .padding(8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .top)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
            .dropDestination(for: String.self) { ids, _ in
                let known = ids.filter { id in usable.contains { $0.id == id } }
                known.forEach { move($0, hide: hides) }
                return !known.isEmpty
            }
        }
    }

    private func tile(_ row: AppRow, hides: Bool) -> some View {
        Button { move(row.id, hide: !hides) } label: {
            VStack(spacing: 4) {
                Image(nsImage: row.icon).resizable().frame(width: 36, height: 36)
                Text(row.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                    .frame(height: 28, alignment: .top)
            }
            .opacity(row.isRunning ? 1 : 0.5)
            .frame(maxWidth: .infinity).padding(.top, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .draggable(row.id)
        .help(row.isRunning ? row.name : "\(row.name)（起動していません）")
        .accessibilityHint(hides ? "いつも出す側に移します" : "ふだんは隠す側に移します")
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(model.hasChanges ? "まだ反映していない変更があります" : "薄く見えるアプリは、起動していません")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("変更を取り消す") { model.draft = model.applied }.disabled(!model.hasChanges)
                Button("反映") { model.applyDraft() }
                    .keyboardShortcut(.defaultAction).disabled(!model.hasChanges)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    private func move(_ id: String, hide: Bool) {
        withAnimation(.snappy(duration: 0.2)) {
            if hide { model.draft.insert(id) } else { model.draft.remove(id) }
        }
    }
}

#if DEBUG
/// Draws the window to a file with sample apps. Reads and changes no settings.
enum SettingsPreview {
    static func render(to folder: URL) {
        func row(_ name: String, _ path: String, running: Bool = true, off: Bool = false) -> AppRow {
            AppRow(id: name, name: name, icon: NSWorkspace.shared.icon(forFile: path), isRunning: running, isOffInSystem: off)
        }
        let rows = [row("Calendar", "/System/Applications/Calendar.app"), row("Google Drive", "/Applications/Google Drive.app"),
                    row("Morisawa Desktop Manager", "/System/Applications/Font Book.app"), row("Magnet", "/Applications/Magnet.app"),
                    row("Music", "/System/Applications/Music.app", running: false), row("Notes", "/System/Applications/Notes.app"),
                    row("Slack", "/Applications/Slack.app", off: true), row("Figma", "/Applications/Figma.app", off: true)]
        let states: [(String, AppModel)] = [
            ("access", AppModel(sample: [], hidden: [], draft: [], hasAccess: false)),
            ("empty", AppModel(sample: rows, hidden: [], draft: [], hasAccess: true)),
            ("chosen", AppModel(sample: rows, hidden: [], draft: ["Google Drive", "Magnet"], hasAccess: true))]
        NSApplication.shared.setActivationPolicy(.prohibited)
        for (name, model) in states {
            for dark in [false, true] {
                let view = NSHostingView(rootView: SettingsView(model: model).background(Color(nsColor: .windowBackgroundColor)))
                view.frame = NSRect(x: 0, y: 0, width: 560, height: 560)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: .now + 0.4)
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }
}
#endif
