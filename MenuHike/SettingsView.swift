import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State var tab = Tab.icons

    enum Tab: CaseIterable {
        case icons, usage
        var title: LocalizedStringKey { self == .icons ? "Icons" : "Usage" }
    }

    private var usable: [AppRow] { model.rows.filter { !$0.isOffInSystem } }
    private var off: [AppRow] { model.rows.filter(\.isOffInSystem) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 220).padding(.top, 14)
            switch tab {
            case .icons: if model.hasAccess { zones } else { access }
            case .usage: usage
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
            if model.hasAccess, tab == .icons { gather }
            if model.hasAccess || tab == .usage { footer }
        }
        .frame(minWidth: 460, minHeight: 420)
    }

    private var access: some View {
        VStack(spacing: 14) {
            Text("First, allow access to one file").font(.title3.bold())
            Text("Menu Hike uses one macOS settings file to show and hide menu bar icons. It changes only the switches of the apps you choose.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Choose File…") { model.requestAccess() }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var usage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Show in the Menu Bar").font(.headline)
                VStack(spacing: 0) {
                    ForEach(StatKind.ordered, id: \.self) { kind in
                        if kind != StatKind.ordered.first { Divider() }
                        usageRow(kind)
                    }
                }
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                Text("To reorder these, hold ⌘ and drag them in the menu bar.").font(.callout).foregroundStyle(.secondary)
                Toggle(isOn: $model.draftExternalAddress) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show the external IP address")
                        Text("Opening the network panel asks country.is for your address and country. Nothing else is sent.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                .padding(.top, 6)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Some macOS processes, such as WindowServer, aren’t included in the list of top processes.")
                    Text("Receiving may not include macOS itself, such as its updates.")
                }
                .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            }
            .padding(20)
        }
    }

    private func usageRow(_ kind: StatKind) -> some View {
        Toggle(isOn: Binding { model.draftStats.contains(kind) } set: { on in
            if on { model.draftStats.insert(kind) } else { model.draftStats.remove(kind) }
        }) {
            HStack(spacing: 14) {
                Image(nsImage: StatDrawing.image(kind, StatsReading(cpu: 0.29, gpu: 0.08, memory: 0.63, received: 1_200_000, sent: 12_000)))
                    .frame(width: 70)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title)
                    Text(kind.explanation).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var zones: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                zone("Always Shown", rows: usable.filter { !model.draft.contains($0.id) }, hides: false)
                zone("Usually Hidden", rows: usable.filter { model.draft.contains($0.id) }, hides: true)
                if !off.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Off in System Settings").font(.headline)
                        Text(off.map(\.name).formatted(.list(type: .and, width: .narrow))).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
    }

    /// Outside the scrolling list, so it is in sight however many apps there are.
    private var gather: some View {
        VStack(spacing: 0) {
            Divider()
            Toggle(isOn: $model.draftGathers) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep hidden icons to the left of the “m”")
                    Text("Puts the “m” to the left of the icons that stay visible. Turn this off to go back to the original order.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    private func zone(_ title: LocalizedStringKey, rows: [AppRow], hides: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Group {
                if rows.isEmpty {
                    Text(hides ? String(localized: "Click icons above, or drag them here, to hide them") : String(localized: "Everything is hidden"))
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
        .help(row.isRunning ? row.name : String(localized: "\(row.name) (not running)"))
        .accessibilityHint(hides ? String(localized: "Moves it to Always Shown") : String(localized: "Moves it to Usually Hidden"))
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(model.hasChanges ? String(localized: "You have changes to apply") : tab == .icons ? String(localized: "Dimmed apps aren’t running") : "")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Discard Changes") { model.discardDraft() }.disabled(!model.hasChanges)
                Button("Apply") { model.applyDraft() }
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
            ("usage", AppModel(sample: rows, hidden: [], draft: [], stats: [.cpu, .memory, .network], hasAccess: true)),
            ("access", AppModel(sample: [], hidden: [], draft: [], hasAccess: false)),
            ("empty", AppModel(sample: rows, hidden: [], draft: [], hasAccess: true)),
            ("chosen", AppModel(sample: rows, hidden: [], draft: ["Google Drive", "Magnet"], hasAccess: true))]
        NSApplication.shared.setActivationPolicy(.prohibited)
        for (name, model) in states {
            for dark in [false, true] {
                let view = NSHostingView(rootView: SettingsView(model: model, tab: name == "usage" ? .usage : .icons).background(Color(nsColor: .windowBackgroundColor)))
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
        renderBar(to: folder.appending(path: "bar.png"))
        renderPanels(to: folder)
    }

    /// The numbers at 2x on a dark and a light bar, enlarged four times.
    private static func renderBar(to file: URL) {
        let samples = [StatsReading(cpu: 0.29, gpu: 0.08, memory: 0.63, received: 1_200_000, sent: 12_000),
                       StatsReading(cpu: 1, gpu: 0, memory: 0.7, received: 0, sent: 123_000_000)]
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1600, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = NSSize(width: 200, height: 50)
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, sample) in samples.enumerated() {
            let y = CGFloat(row) * 25
            (row == 0 ? NSColor(red: 0.16, green: 0.35, blue: 0.82, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: 200, height: 25).fill()
            var x: CGFloat = 10
            for kind in StatKind.ordered {
                let image = StatDrawing.image(kind, sample)
                let tinted = NSImage(size: image.size, flipped: false) { r in
                    image.draw(in: r); (row == 0 ? NSColor.white : .black).set(); r.fill(using: .sourceIn); return true
                }
                tinted.draw(at: NSPoint(x: x, y: y + 1.5), from: .zero, operation: .sourceOver, fraction: 1)
                x += image.size.width + 12
            }
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
