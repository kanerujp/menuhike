import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State var tab = Tab.icons
    @Environment(\.colorScheme) private var colorScheme

    enum Tab: CaseIterable {
        case general, icons, usage, spacing, about
        var title: LocalizedStringKey {
            switch self { case .icons: "Icons"; case .spacing: "Spacing"; case .usage: "Usage"; case .general: "General"; case .about: "About" }
        }
    }

    private var usable: [AppRow] { model.rows.filter { !$0.isOffInSystem || model.draft.contains($0.id) } }
    private var off: [AppRow] { model.rows.filter { $0.isOffInSystem && !model.draft.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 440).padding(.top, 14)
            switch tab {
            case .icons: if model.hasAccess { zones } else { access }
            case .spacing: spacing
            case .usage: usage
            case .general: general
            case .about: about
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
            if model.hasAccess, tab == .icons { gather }
            if tab != .general, tab != .about, model.hasAccess || tab != .icons { footer }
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
            Button("Allow Access…") { model.requestAccess() }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var general: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Startup").font(.headline)
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding { model.loginItem == .enabled || model.loginItem == .requiresApproval } set: { model.setOpensAtLogin($0) }) {
                        Text("Open Menu Hike at login").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    if model.loginItem == .requiresApproval {
                        HStack {
                            Text("Turn on Menu Hike in Login Items to allow this.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                Text("Appearance").font(.headline).padding(.top, 6)
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $model.look) {
                        ForEach(Look.allCases, id: \.self) { Text($0.title) }
                    }
                    .pickerStyle(.segmented).buttonSizing(.flexible).labelsHidden().accessibilityLabel("Appearance")
                    Text("For this window and the panels that open from the numbers. macOS picks the color of the menu bar icons.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            }
            .padding(20)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.readLoginItem() }
    }

    private func delayTitle(_ seconds: Int) -> LocalizedStringKey {
        switch seconds { case 0: "Never"; case 60: "After 1 minute"; default: "After \(seconds) seconds" }
    }

    /// Where donations go. Until a page is chosen the button shows but can’t be pressed.
    private static let donationPage: URL? = nil

    private var about: some View {
        let info = Bundle.main.infoDictionary
        let name = Bundle.main.url(forResource: "wordmark", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        return ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    VStack(spacing: 8) {
                        // The system's image has empty space around the icon: 824 of its 1024 points are the icon, here 56.
                        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 69.6, height: 69.6).padding(-6.8)
                            .accessibilityHidden(true)
                        Image(nsImage: name ?? NSImage()).renderingMode(.template).resizable().scaledToFit().frame(width: 86)
                            .foregroundStyle(colorScheme == .dark ? Color(red: 0xF5 / 255, green: 0xF3 / 255, blue: 0xEF / 255) : Color(red: 0x35 / 255, green: 0x31 / 255, blue: 0x2C / 255))
                            .accessibilityLabel(Text(verbatim: "Menu Hike"))
                    }
                    Text("Version \(info?["CFBundleShortVersionString"] as? String ?? "–")").foregroundStyle(.secondary).textSelection(.enabled)
                    Text("A small app that tidies the Mac’s menu bar.")
                }
                .padding(.top, 24)
                VStack(alignment: .leading, spacing: 14) {
                    note("Your Data", "Menu Hike doesn’t collect anything. It goes online only to look up the external IP address, which you can turn off in Usage.")
                    Divider()
                    note("Thanks To", "[country.is](https://country.is) – external IP address and country")
                }
                .padding(14)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text("If you like Menu Hike,\nbuy me a coffee ($5).")
                            .lineSpacing(2).fixedSize()
                            .padding(.horizontal, 16).padding(.vertical, 10).padding(.trailing, SpeechBubble.tail)
                            .background(.quaternary.opacity(0.5), in: SpeechBubble())
                        Image(nsImage: Bundle.main.url(forResource: "character", withExtension: "png").flatMap(NSImage.init(contentsOf:)) ?? NSImage())
                            // 24 × 50 dots. The file already has three pixels per dot, which is its exact size on a Retina display.
                            .resizable().interpolation(.none).frame(width: 36, height: 75).accessibilityHidden(true)
                    }
                    VStack(spacing: 6) {
                        Button { Self.donationPage.map { _ = NSWorkspace.shared.open($0) } } label: {
                            Label("Support Menu Hike", systemImage: "heart").padding(.horizontal, 6)
                        }
                        .controlSize(.large)
                        .disabled(Self.donationPage == nil)
                        if Self.donationPage == nil { Text("Coming soon").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Text(verbatim: info?["NSHumanReadableCopyright"] as? String ?? "").font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }

    private func note(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var spacing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Space Between Icons").font(.headline)
                VStack(spacing: 14) {
                    sample
                    HStack(spacing: 12) {
                        Text("Narrow").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding { Double(model.draftSpacing) } set: { model.draftSpacing = Int($0) },
                               in: 0...Double(max(Spacing.standard, model.spacing)), step: 2)
                            .accessibilityLabel("Space Between Icons")
                        Text("Standard").font(.caption).foregroundStyle(.secondary)
                        Text(model.draftSpacing, format: .number).monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                    HStack {
                        Text("This is a macOS setting. It stays after you quit Menu Hike.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Use Standard") { model.draftSpacing = Spacing.standard }
                            .controlSize(.small).disabled(model.draftSpacing == Spacing.standard)
                    }
                }
                .padding(14)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                if model.hasAccess { reopening } else {
                    Text("To choose which apps to reopen, allow access to the file in Icons first.").font(.callout).foregroundStyle(.secondary)
                }
                emptyIcons
            }
            .padding(20)
        }
    }

    private var emptyIcons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Empty Icons").font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(model.draftSpacers) { spacer in
                    HStack(spacing: 12) {
                        Image(nsImage: EmptyIconItems.outline(CGFloat(spacer.width))).foregroundStyle(.secondary)
                            .frame(width: CGFloat(EmptyIcon.widths.upperBound))
                        Slider(value: Binding { Double(spacer.width) } set: { model.setWidth(Int($0), ofSpacer: spacer.id) },
                               in: Double(EmptyIcon.widths.lowerBound)...Double(EmptyIcon.widths.upperBound), step: Double(EmptyIcon.step))
                            .accessibilityLabel("Width")
                        Text(spacer.width, format: .number).monospacedDigit().frame(width: 24, alignment: .trailing)
                        Button { model.removeSpacer(spacer.id) } label: {
                            Label("Remove", systemImage: "minus.circle").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless).help("Remove")
                    }
                }
                if !model.draftSpacers.isEmpty { Divider() }
                HStack {
                    Text("Leaves a gap where you want one. While this window is open you can see its outline. To move it, hold ⌘ and drag it in the menu bar.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button("Add") { EmptyIcon.next(after: model.draftSpacers).map { model.draftSpacers.append($0) } }
                        .controlSize(.small).disabled(EmptyIcon.next(after: model.draftSpacers) == nil)
                }
            }
            .padding(14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
        .padding(.top, 6)
    }

    /// Looks like part of a menu bar, with the spacing being chosen.
    private var sample: some View {
        HStack(spacing: CGFloat(model.draftSpacing)) {
            ForEach(["cloud.fill", "tray.full.fill", "shield.fill"], id: \.self) { Image(systemName: $0).font(.system(size: 14)) }
            Image(nsImage: MarkItem.image())
            ForEach([StatKind.cpu, .gpu, .memory], id: \.self) {
                Image(nsImage: StatDrawing.image($0, StatsReading(cpu: 0.29, gpu: 0.08, memory: 0.63)))
            }
            ForEach(["wifi", "battery.75percent"], id: \.self) { Image(systemName: $0).font(.system(size: 14)) }
        }
        .foregroundStyle(.white)
        .animation(.snappy(duration: 0.2), value: model.draftSpacing)
        .frame(maxWidth: .infinity).frame(height: 34)
        .background(Color(red: 0.16, green: 0.35, blue: 0.82), in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var reopening: some View {
        let changing = model.draftSpacing != model.spacing
        let shown = model.spacingRows.filter { changing || $0.isBehind || model.reopening.contains($0.id) }
        if changing {
            Text("The icons of macOS, such as Wi-Fi and the clock, change with Apply and disappear for a moment. The gaps between them stay as they are.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
        Text(changing ? "Reopen with Apply" : "Not Changed Yet").font(.headline).padding(.top, 6)
        if shown.isEmpty {
            Text("All open apps have the current spacing.").foregroundStyle(.secondary)
        } else {
            Text("An app takes the new spacing when it starts. Apps that aren’t reopened change the next time you open them.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(shown) { row in
                    if row.id != shown.first?.id { Divider() }
                    reopeningRow(row, changing: changing)
                }
            }
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
    }

    private func reopeningRow(_ row: SpacingRow, changing: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: row.icon).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                if model.refused.contains(row.id) {
                    Text("It didn’t quit. It changes after you restart the Mac.").font(.caption).foregroundStyle(.secondary)
                } else { switch row.kind {
                case .menuBarOnly: EmptyView()
                case .hasWindows: Text("Has windows. Save your work first.").font(.caption).foregroundStyle(.secondary)
                case .protected: Text("Not reopened, because it protects this Mac or its connection.").font(.caption).foregroundStyle(.secondary)
                } }
            }
            Spacer()
            if model.reopening.contains(row.id) {
                Text("Waiting for it to quit…").font(.caption).foregroundStyle(.secondary)
                ProgressView().controlSize(.small)
            } else if row.kind != .protected {
                if changing {
                    Toggle(isOn: Binding { model.reopens.contains(row.id) } set: { on in
                        if on { model.reopens.insert(row.id) } else { model.reopens.remove(row.id) }
                    }) { Text(row.name) }.toggleStyle(.switch).labelsHidden()
                } else {
                    Button("Reopen") { model.reopen(row.id) }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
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
                    Text("CPU temperature may differ from other apps by a few degrees, because each works it out in its own way.")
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
                Image(nsImage: StatDrawing.image(kind, StatsReading(cpu: 0.29, gpu: 0.08, memory: 0.63, temperature: 45, received: 1_200_000, sent: 12_000)))
                    .frame(width: 70)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title)
                    Text(kind.explanation).font(.caption).foregroundStyle(.secondary)
                    if !kind.isAvailable {
                        Text("This Mac doesn’t give a value.").font(.caption).foregroundStyle(.secondary)
                    } else if kind == .temperature, !TestedChip.isTested {
                        Text("Not tried on this Mac’s chip yet. The value may be wrong.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .disabled(!kind.isAvailable)
    }

    private var zones: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                zone("Always Shown", rows: usable.filter { !model.draft.contains($0.id) }, hides: false)
                zone("Usually Hidden", rows: usable.filter { model.draft.contains($0.id) }, hides: true)
                if !off.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        zone("Off in System Settings", rows: off, hides: false)
                        Text("Move one to Usually Hidden, and clicking the “mh” shows it too.").font(.caption).foregroundStyle(.secondary)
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
                    Text("Keep hidden icons to the left of the “mh”")
                    Text("Puts the “mh” to the left of the icons that stay visible. Turn this off to go back to the original order.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider().padding(.horizontal, 20)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hide again automatically")
                    Text("The time starts when the pointer leaves the menu bar. It waits while a menu is open.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Picker("", selection: $model.draftAutoHide) {
                    ForEach(IdleCountdown.choices, id: \.self) { Text(delayTitle($0)) }
                }
                .labelsHidden().fixedSize().accessibilityLabel("Hide again automatically")
            }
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
                let known = ids.filter { id in model.rows.contains { $0.id == id } }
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

/// A rounded box that grows with its text, with a small tail on the right for the character beside it.
private nonisolated struct SpeechBubble: Shape {
    static let tail: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let edge = rect.maxX - Self.tail
        let box = Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width - Self.tail, height: rect.height), cornerRadius: 10)
        // Starts inside the box, so the two join into one outline.
        let tail = Path { p in
            p.move(to: CGPoint(x: edge - 2, y: rect.minY + 10))
            p.addLine(to: CGPoint(x: edge, y: rect.minY + 10))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 14))
            p.addLine(to: CGPoint(x: edge, y: rect.minY + 20))
            p.addLine(to: CGPoint(x: edge - 2, y: rect.minY + 20))
            p.closeSubpath()
        }
        return box.union(tail)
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
                    row("Slack", "/Applications/Slack.app", off: true), row("Figma", "/Applications/Figma.app", off: true)] + [SystemIcon.wifi, .bluetooth, .battery, .focus, .inputMenu].map { $0.row(isOff: false) } + [SystemIcon.sound, .nowPlaying].map { $0.row(isOff: true) }
        let spacingRows = rows.prefix(5).enumerated().map { n, r in
            SpacingRow(id: r.id, name: r.name, icon: r.icon, kind: n == 0 ? .hasWindows : n == 3 ? .protected : .menuBarOnly, isBehind: n != 1)
        }
        let states: [(String, AppModel)] = [
            ("usage", AppModel(sample: rows, hidden: [], draft: [], stats: [.cpu, .memory, .temperature, .network], hasAccess: true)),
            ("spacing", AppModel(sample: rows, hidden: [], draft: [], spacing: (16, 10, spacingRows), hasAccess: true)),
            ("spacing-behind", AppModel(sample: rows, hidden: [], draft: [], spacing: (10, 10, spacingRows), hasAccess: true)),
            ("spacing-empty", AppModel(sample: rows, hidden: [], draft: [], spacing: (10, 10, []), spacers: [EmptyIcon(id: 1, width: 12), EmptyIcon(id: 2, width: 40)], hasAccess: true)),
            ("general", AppModel(sample: rows, hidden: [], draft: [], hasAccess: true)),
            ("about", AppModel(sample: rows, hidden: [], draft: [], hasAccess: true)),
            ("access", AppModel(sample: [], hidden: [], draft: [], hasAccess: false)),
            ("empty", AppModel(sample: rows, hidden: [], draft: [], hasAccess: true)),
            ("all", AppModel(sample: SystemIcon.known.map { $0.row(isOff: $0 == .hearing) }, hidden: [], draft: [], hasAccess: true)),
            ("chosen", AppModel(sample: rows, hidden: [], draft: ["Google Drive", "Magnet", SystemIcon.bluetooth.id], hasAccess: true))]
        NSApplication.shared.setActivationPolicy(.prohibited)
        pressEmptyIconButtons()
        for (name, model) in states {
            for dark in [false, true] {
                let view = NSHostingView(rootView: SettingsView(model: model, tab: name == "usage" ? .usage : name == "general" ? .general : name == "about" ? .about : name.hasPrefix("spacing") ? .spacing : .icons).background(Color(nsColor: .windowBackgroundColor)))
                view.frame = NSRect(x: 0, y: 0, width: 560, height: name == "empty" ? 900 : 560)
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
        let alert = UntestedSystemAlert.make(OperatingSystemVersion(majorVersion: 27, minorVersion: 4, patchVersion: 0))
        alert.window.appearance = NSAppearance(named: .aqua)
        alert.layout()
        if let view = alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "untested.png"))
        }
        renderPanels(to: folder)
    }

    /// Presses Add and Remove like a user would. A mistake in there once made the app crash.
    private static func pressEmptyIconButtons() {
        let model = AppModel(sample: [], hidden: [], draft: [], spacers: [EmptyIcon(id: 1), EmptyIcon(id: 2, width: 40), EmptyIcon(id: 3)], hasAccess: true)
        let view = NSHostingView(rootView: SettingsView(model: model, tab: .spacing))
        view.frame = NSRect(x: 0, y: 0, width: 560, height: 900)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
        /// Clicks down a column until the number of empty icons changes.
        func press(_ name: String, x: CGFloat) {
            let before = model.draftSpacers.map(\.id)
            for y in stride(from: CGFloat(100), to: 890, by: 6) {
                view.layoutSubtreeIfNeeded()
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 900 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map(window.sendEvent)
                }
                RunLoop.current.run(until: .now + 0.02)
                if model.draftSpacers.map(\.id) != before { return print("\(name): \(before) → \(model.draftSpacers.map(\.id))") }
            }
            print("\(name): nothing was pressed"); exit(1)
        }
        for _ in 0..<3 { press("Remove", x: CGFloat(removeX)) }
        press("Add", x: 505)
        press("Remove", x: CGFloat(removeX))
        window.orderOut(nil)
    }
    private static let removeX = 517

    /// The numbers at 2x on a dark and a light bar, enlarged four times.
    private static func renderBar(to file: URL) {
        let samples = [StatsReading(cpu: 0.29, gpu: 0.08, memory: 0.63, temperature: 45, received: 1_200_000, sent: 12_000),
                       StatsReading(cpu: 1, gpu: 0, memory: 0.7, temperature: 104, received: 0, sent: 123_000_000)]
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1920, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = NSSize(width: 240, height: 50)
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, sample) in samples.enumerated() {
            let y = CGFloat(row) * 25
            (row == 0 ? NSColor(red: 0.16, green: 0.35, blue: 0.82, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: 240, height: 25).fill()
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
