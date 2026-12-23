import AppKit
import Observation
import OSLog
import SwiftUI

/// What an open panel shows.
@Observable
final class PanelModel {
    var kind: StatKind
    var history: [StatsPoint] = []
    var memory: SystemStats.Memory?
    var pressure: Double?
    var swap: Double?
    var localAddress: String?
    var showsExternal = false
    var external: ExternalAddress?
    /// The heaviest apps, or nil while the first measurement is still running.
    var apps: [AppUsage]?
    /// Where the arrow points, from the left edge of the card.
    var arrowX: CGFloat = PanelStyle.width / 2
    var now: StatsReading { history.last?.reading ?? StatsReading() }

    init(kind: StatKind) { self.kind = kind }
}

/// A borderless window that can still take Esc and clicks.
private final class PanelWindow: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// Opens under the number that was clicked. Apps are looked at only while a panel is open.
final class StatPanel: NSObject {
    var onSettings: () -> Void = {}
    var showsExternalAddress = true
    var look = Look.system { didSet { window?.appearance = look.appearance } }
    private let external = ExternalAddressCache()
    private static let log = Logger(subsystem: "jp.kaneru.menuhike", category: "panel")
    private let sampler: StatsSampler
    private var model: PanelModel?
    private var window: PanelWindow?
    private var watchers: [Any] = []
    private var anchorX: CGFloat = 0, barBottom: CGFloat = 0, screen = CGRect.zero
    private var processes: [pid_t: ProcessUsage.Sample]?, processesTime = ContinuousClock.now
    private var closed: (kind: StatKind, time: Date)?

    init(sampler: StatsSampler) { self.sampler = sampler }

    func toggle(_ kind: StatKind, from button: NSStatusBarButton) {
        // The click that closes the panel also reaches the number.
        if let closed, closed.kind == kind, closed.time.timeIntervalSinceNow > -0.4 { return }
        let wasOpen = model?.kind
        close()
        if wasOpen == kind { return }
        guard locate(button) else { return }

        let model = PanelModel(kind: kind)
        self.model = model
        processes = nil
        update()
        sampler.isFast = true

        let view = StatPanelView(
            model: model,
            onSettings: { [weak self] in self?.close(); self?.onSettings() },
            onActivityMonitor: { [weak self] in
                self?.close()
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            })
            .padding([.horizontal, .bottom], PanelStyle.margin)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.fit($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = NSHostingView(rootView: view)
        // The window's size is set in fit(_:), from the top down, so it never grows up past the menu bar.
        host.sizingOptions = []
        let window = PanelWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.appearance = look.appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.onCancel = { [weak self] in self?.close() }
        window.contentView = host
        self.window = window
        fit(NSHostingView(rootView: view).fittingSize)
        window.makeKeyAndOrderFront(nil)
        watch(window)
    }

    private func locate(_ button: NSStatusBarButton) -> Bool {
        let clicked = [.leftMouseDown, .leftMouseUp].contains(NSApp.currentEvent?.type)
        let pointer = NSEvent.mouseLocation
        let item = button.window.map { $0.convertToScreen(button.convert(button.bounds, to: nil)) }
        guard let on = NSScreen.screens.first(where: { clicked && $0.frame.insetBy(dx: -1, dy: -1).contains(pointer) }) ?? button.window?.screen ?? .main else { return false }
        screen = on.frame
        anchorX = PanelPlacement.anchorX(item: item, pointer: pointer, clicked: clicked)
        barBottom = PanelPlacement.barBottom(screen: on.frame, visible: on.visibleFrame, barHeight: max(on.safeAreaInsets.top, NSStatusBar.system.thickness))
        Self.log.notice("item \(item.map(NSStringFromRect) ?? "none", privacy: .public) pointer \(NSStringFromPoint(pointer), privacy: .public) clicked \(clicked) anchor \(self.anchorX) bar \(self.barBottom)")
        return true
    }

    private func fit(_ size: CGSize) {
        guard let window, let model, size.width > 0, size.height > 0 else { return }
        let place = PanelPlacement.place(size: size, anchorX: anchorX, barBottom: barBottom, screen: screen, margin: PanelStyle.margin, arrowInset: 26)
        if model.arrowX != place.arrowX - PanelStyle.margin { model.arrowX = place.arrowX - PanelStyle.margin }
        if window.frame != place.frame { window.setFrame(place.frame, display: true) }
    }

    /// Any click elsewhere closes the panel, and so does changing app, space or screen.
    private func watch(_ window: NSWindow) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let w = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in MainActor.assumeIsolated { self?.close() } }) { watchers.append(w) }
        if let w = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self, weak window] event in
            if event.window !== window { self?.close() }
            return event
        }) { watchers.append(w) }
        NotificationCenter.default.addObserver(self, selector: #selector(close), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(close), name: name, object: nil)
        }
    }

    @objc private func close() {
        guard let window else { return }
        watchers.forEach(NSEvent.removeMonitor); watchers = []
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let model { closed = (model.kind, .now) }
        model = nil; processes = nil
        self.window = nil
        window.orderOut(nil)
        sampler.isFast = false
    }

    func update() {
        guard let model else { return }
        model.history = sampler.history
        if model.kind == .network {
            model.localAddress = NetworkAddress.local()
            model.showsExternal = showsExternalAddress
            if showsExternalAddress {
                external.refresh(network: NetworkAddress.signature()) { [weak self, weak model] in model?.external = self?.external.value }
                model.external = external.value
            }
        }
        if model.kind == .memory {
            model.memory = SystemStats.memory()
            model.pressure = SystemStats.memoryPressure()
            model.swap = SystemStats.swapUsed()
        }
        guard model.kind == .cpu || model.kind == .memory else { return }
        let time = ContinuousClock.now, new = ProcessUsage.sample()
        let apps = ProcessUsage.apps(from: processes, to: new, seconds: (time - processesTime) / .seconds(1), cores: ProcessInfo.processInfo.activeProcessorCount)
        if model.kind == .memory {
            model.apps = Array(apps.sorted { $0.memory > $1.memory }.prefix(5))
        } else if processes != nil {
            model.apps = Array(apps.sorted { ($0.cpu ?? 0, $0.path) > ($1.cpu ?? 0, $1.path) }.prefix(5))
        }
        processes = new; processesTime = time
    }
}

/// Sizes and colours from the Figma frame "MenuHike-panels 1".
enum PanelStyle {
    nonisolated static let width: CGFloat = 280, arrowHeight: CGFloat = 9
    /// Room around the card for its shadow.
    static let margin: CGFloat = 24

    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        })
    }
    static let card = pair(0xfafafa, 0x22212c), ink = pair(0x282730, 0xf8f8f2), quiet = pair(0x71717a, 0xaaa5bd), line = pair(0xe2e2e8, 0x454158)
    static let green = pair(0x39d144, 0x39d144), purple = pair(0x9a6cf0, 0x9a6cf0), orange = pair(0xf9a13a, 0xf9a13a), blue = pair(0x19d3ec, 0x19d3ec)
    static let badge = pair(0x22212c, 0xff80bf)
}

/// The card with its arrow, as one shape so the shadow follows both.
private nonisolated struct CardShape: Shape {
    var arrowX: CGFloat
    func path(in r: CGRect) -> Path {
        let h = PanelStyle.arrowHeight, top = r.minY + h
        var arrow = Path()
        arrow.move(to: CGPoint(x: arrowX - 9, y: top + 1))
        arrow.addLine(to: CGPoint(x: arrowX - 9, y: top))
        arrow.addArc(tangent1End: CGPoint(x: arrowX, y: r.minY), tangent2End: CGPoint(x: arrowX + 9, y: top), radius: 2)
        arrow.addLine(to: CGPoint(x: arrowX + 9, y: top))
        arrow.addLine(to: CGPoint(x: arrowX + 9, y: top + 1))
        arrow.closeSubpath()
        return Path(roundedRect: CGRect(x: r.minX, y: top, width: r.width, height: r.height - h), cornerRadius: 12, style: .circular).union(arrow)
    }
}

struct StatPanelView: View {
    let model: PanelModel
    var onSettings: () -> Void = {}
    var onActivityMonitor: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            switch model.kind {
            case .cpu, .gpu, .temperature: HistoryChart(kind: model.kind, points: model.history).padding(.top, 12)
            case .memory: parts.padding(.top, 14)
            case .network: HistoryChart(kind: .network, points: model.history).padding(.top, 19)
            }
            switch model.kind {
            case .cpu, .memory: divider(above: model.kind == .cpu ? 10 : 15); apps
            case .network: divider(above: 10); addresses
            case .gpu, .temperature: EmptyView()
            }
            divider(above: model.kind == .gpu || model.kind == .temperature ? 10 : 15)
            footer
        }
        .font(.system(size: 12)).foregroundStyle(PanelStyle.ink)
        .padding(.horizontal, 16).padding(.top, 19 + PanelStyle.arrowHeight).padding(.bottom, 14)
        .frame(width: PanelStyle.width)
        .background {
            CardShape(arrowX: model.arrowX).fill(PanelStyle.card)
                .shadow(color: .black.opacity(0.16), radius: 9, y: 5)
                .shadow(color: .black.opacity(0.2), radius: 0.5)
        }
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(model.kind.title).font(.system(size: 23))
            Spacer()
            switch model.kind {
            case .cpu: total(StatText.percent(model.now.cpu))
            case .gpu: total(StatText.percent(model.now.gpu))
            case .memory: total(StatText.percent(model.now.memory))
            case .temperature: total(StatText.degrees(model.now.temperature))
            case .network:
                Grid(alignment: .trailing, horizontalSpacing: 7, verticalSpacing: 2) {
                    speed("↑", "Sending", model.now.sent, PanelStyle.blue)
                    speed("↓", "Receiving", model.now.received, PanelStyle.orange)
                }
            }
        }
        .lineLimit(1)
        .frame(height: 17)
    }

    private func total(_ value: String) -> some View { Text(verbatim: value).font(.system(size: 23)).monospacedDigit() }

    private func speed(_ arrow: String, _ title: LocalizedStringKey, _ value: Double?, _ color: Color) -> some View {
        GridRow {
            HStack(spacing: 1) { Text(verbatim: arrow).foregroundStyle(color).accessibilityHidden(true); Text(title) }.gridColumnAlignment(.leading)
            Text(StatText.rate(value)).monospacedDigit()
        }
        .frame(height: 15)
    }

    @ViewBuilder private var parts: some View {
        if let m = model.memory {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { g in
                    HStack(spacing: 0) {
                        ForEach(Array(zip([m.app, m.wired, m.compressed], [PanelStyle.green, PanelStyle.purple, PanelStyle.orange]).enumerated()), id: \.offset) { _, part in
                            Rectangle().fill(part.1).frame(width: max(0, g.size.width * part.0 / m.total))
                        }
                        Rectangle().fill(PanelStyle.line)
                    }
                }
                .frame(height: 10).clipShape(.capsule).accessibilityHidden(true)
                VStack(spacing: 4) {
                    row("App Memory", StatText.bytes(m.app), dot: PanelStyle.green)
                    row("Wired", StatText.bytes(m.wired), dot: PanelStyle.purple)
                    row("Compressed", StatText.bytes(m.compressed), dot: PanelStyle.orange)
                    row("Available", StatText.bytes(m.total - m.used), dot: PanelStyle.line)
                }
                .padding(.top, 6)
                divider(above: 15)
                row("Memory Pressure", StatText.percent(model.pressure)).padding(.top, 14)
                Capsule().fill(PanelStyle.line).frame(height: 7)
                    .overlay(alignment: .leading) { Capsule().fill(PanelStyle.green).frame(width: max(7, 248 * min(1, model.pressure ?? 0))).opacity(model.pressure == nil ? 0 : 1) }
                    .padding(.top, 5).accessibilityHidden(true)
                divider(above: 15)
                row("Swap Used", model.swap.map(StatText.bytes) ?? "–").padding(.top, 15)
            }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Top Processes").font(.system(size: 11)).foregroundStyle(PanelStyle.quiet).frame(height: 13).padding(.top, 15)
            VStack(spacing: 6) {
                if let apps = model.apps {
                    ForEach(apps) { app in
                        HStack(spacing: 8) {
                            // Icons carry a clear border, so they are drawn a little larger than the 13 pt they take up.
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 16, height: 16).padding(-1.5)
                            Text(name(app.path)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(model.kind == .cpu ? share(app.cpu) : StatText.bytes(Double(app.memory))).monospacedDigit()
                        }
                        .frame(height: 15)
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    Text("Measuring…").foregroundStyle(PanelStyle.quiet).frame(maxWidth: .infinity, minHeight: 99, alignment: .topLeading)
                }
            }
            .padding(.top, 7)
        }
    }

    private var addresses: some View {
        VStack(spacing: 4) {
            AddressRow(title: "Local IP", address: model.localAddress)
            if model.showsExternal { AddressRow(title: "External IP", address: model.external?.address, country: model.external?.country) }
        }
        .padding(.top, 15)
    }

    private var footer: some View {
        HStack(spacing: 0) {
            Button(action: onActivityMonitor) { HStack(spacing: 2) { Image(systemName: "waveform.path.ecg").font(.system(size: 10)); Text("Activity Monitor") } }
            Spacer()
            Button(action: onSettings) { HStack(spacing: 2) { Image(systemName: "gearshape").font(.system(size: 10)); Text(String(localized: "Settings…")) } }
        }
        .buttonStyle(PanelButtonStyle()).font(.system(size: 11)).frame(height: 13).padding(.top, 9)
    }

    private func divider(above: CGFloat) -> some View {
        Rectangle().fill(PanelStyle.line).frame(height: 0.5).padding(.top, above).padding(.bottom, -0.5)
    }

    private func row(_ title: LocalizedStringKey, _ value: String, dot: Color? = nil) -> some View {
        HStack(spacing: 6) {
            if let dot { RoundedRectangle(cornerRadius: 2).fill(dot).frame(width: 8, height: 8) }
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
        }
        .frame(height: 15)
        .accessibilityElement(children: .combine)
    }

    private func share(_ n: Double?) -> String { (n ?? 0).formatted(.percent.precision(.fractionLength(1))) }
    private func name(_ path: String) -> String {
        let n = FileManager.default.displayName(atPath: path)
        return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
    }
}

private struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1).contentShape(.rect.inset(by: -6))
    }
}

/// Click anywhere on the address to copy it.
private struct AddressRow: View {
    let title: LocalizedStringKey
    let address: String?
    var country: String?
    @State private var copied = false

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
            Spacer()
            if let address {
                if let country {
                    let name = Locale.current.localizedString(forRegionCode: country) ?? country
                    Text(verbatim: country).font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(height: 13)
                        .background(PanelStyle.badge, in: .rect(cornerRadius: 3))
                        .padding(.trailing, 6)
                        .help(name).accessibilityLabel(name)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(address, forType: .string)
                    copied = true
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: address).monospacedDigit()
                        Image(systemName: copied ? "checkmark" : "square.on.square").font(.system(size: 8.5)).foregroundStyle(PanelStyle.quiet).frame(width: 9)
                    }
                }
                .buttonStyle(PanelButtonStyle())
                .help("Copy")
                .accessibilityHint("Copy")
                .task(id: copied) {
                    guard copied, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
                    copied = false
                }
            } else { Text(verbatim: "–") }
        }
        .frame(height: 15)
    }
}

/// The last five minutes. Point at it to read a moment.
private struct HistoryChart: View {
    let kind: StatKind
    let points: [StatsPoint]
    @State private var pointer: CGFloat?

    private static let height: CGFloat = 80, left: CGFloat = 32, width: CGFloat = 216
    private struct Line { let color: Color, value: (StatsReading) -> Double? }
    private var lines: [Line] {
        switch kind {
        case .cpu: [Line(color: PanelStyle.green) { $0.cpu }]
        case .gpu: [Line(color: PanelStyle.purple) { $0.gpu }]
        case .memory: [Line(color: PanelStyle.green) { $0.memory }]
        case .temperature: [Line(color: PanelStyle.orange) { $0.temperature }]
        case .network: [Line(color: PanelStyle.blue) { $0.sent }, Line(color: PanelStyle.orange) { $0.received }]
        }
    }
    private var end: Date { points.last?.time ?? .now }
    private var scale: RateScale { RateScale(peak: points.flatMap { [$0.reading.sent ?? 0, $0.reading.received ?? 0] }.max() ?? 0) }
    private func x(_ p: StatsPoint) -> CGFloat { (1 + p.time.timeIntervalSince(end) / StatsSampler.span) * Self.width }
    private var chosen: StatsPoint? { pointer.flatMap { at in points.min { abs(x($0) - at) < abs(x($1) - at) } } }

    var body: some View {
        let scale = kind == .network ? self.scale : nil
        let labels = scale?.labels ?? (kind == .temperature ? ["100°", "75°", "50°", "25°", "0°"] : ["100%", "75%", "50%", "25%", "0%"])
        VStack(alignment: .leading, spacing: 0) {
            if let scale { Text(verbatim: scale.unit).font(.system(size: 9)).frame(height: 11).padding(.leading, Self.left) }
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .trailing, spacing: 9) {
                    ForEach(labels.indices, id: \.self) { Text(verbatim: labels[$0]).font(.system(size: 9)).frame(height: 11) }
                }
                .monospacedDigit().lineLimit(1).fixedSize().frame(width: Self.left - 6, alignment: .trailing)
                graph(top: scale?.top ?? (kind == .temperature ? 100 : 1)).frame(width: Self.width, height: Self.height).padding(.top, 5.5)
            }
            .frame(height: 91, alignment: .top)
            HStack {
                if let chosen {
                    Text(chosen.time, format: .dateTime.hour().minute().second())
                    Spacer()
                    Text(reading(chosen.reading)).foregroundStyle(PanelStyle.ink)
                } else {
                    Text("5 min ago")
                    Spacer()
                    Text("Now")
                }
            }
            .font(.system(size: 10)).monospacedDigit().frame(height: 12).padding(.leading, Self.left).padding(.top, -1)
        }
        .foregroundStyle(PanelStyle.quiet)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Last 5 minutes"))
        .accessibilityValue(reading(points.last?.reading ?? StatsReading()))
    }

    private func graph(top: Double) -> some View {
        Canvas { context, size in
            for i in 0...4 {
                let y = size.height * Double(i) / 4
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(PanelStyle.line), lineWidth: 0.5)
            }
            context.clip(to: Path(CGRect(x: 0, y: -2, width: size.width, height: size.height + 3)))
            for line in lines {
                let spots = points.compactMap { p in line.value(p.reading).map { CGPoint(x: x(p), y: size.height * (1 - min(1, $0 / top))) } }
                guard let first = spots.first, let last = spots.last, spots.count > 1 else { continue }
                var path = Path(); path.addLines(spots)
                var area = path
                area.addLine(to: CGPoint(x: last.x, y: size.height)); area.addLine(to: CGPoint(x: first.x, y: size.height)); area.closeSubpath()
                context.fill(area, with: .color(line.color.opacity(0.316)))
                context.stroke(path, with: .color(line.color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
            if let chosen {
                context.stroke(Path { $0.move(to: CGPoint(x: x(chosen), y: 0)); $0.addLine(to: CGPoint(x: x(chosen), y: size.height)) }, with: .color(PanelStyle.quiet), lineWidth: 1)
            }
        }
        .contentShape(.rect)
        .onContinuousHover { if case .active(let at) = $0 { pointer = at.x } else { pointer = nil } }
    }

    private func reading(_ r: StatsReading) -> String {
        switch kind {
        case .network: "↑ \(StatText.rate(r.sent))  ↓ \(StatText.rate(r.received))"
        case .temperature: StatText.degrees(r.temperature)
        case .cpu, .gpu, .memory: StatText.percent(lines[0].value(r))
        }
    }
}

#if DEBUG
extension SettingsPreview {
    static func renderPanels(to folder: URL) {
        let models = StatKind.ordered.map { kind in
            let model = PanelModel(kind: kind)
            model.history = (0..<61).map { i in
                let x = Double(i)
                return StatsPoint(time: .now - Double(60 - i) * 5, reading: StatsReading(
                    cpu: 0.22 + 0.1 * sin(x / 4) + (i > 40 && i < 48 ? 0.45 : 0), gpu: 0.1 + 0.08 * sin(x / 3), memory: 0.65,
                    temperature: 44 + 5 * sin(x / 6) + (i > 40 && i < 48 ? 22 : 0),
                    received: i > 20 && i < 34 ? 2_400_000 : 60_000, sent: 180_000 + 120_000 * sin(x / 5)))
            }
            model.memory = .init(app: 8.3e9, wired: 2.9e9, compressed: 4.8e9, total: 25.77e9)
            model.pressure = 0.31; model.swap = 0; model.localAddress = "192.168.1.10"; model.showsExternal = true
            model.external = ExternalAddress(response: Data(#"{"ip":"203.0.113.10","country":"JP"}"#.utf8))
            model.apps = [("/Applications/Google Chrome.app", 0.058, 2_900_000_000), ("/Applications/Xcode.app", 0.031, 2_100_000_000), ("/System/Applications/Notes.app", 0.012, 640_000_000),
                          ("/System/Applications/Music.app", 0.004, 420_000_000), ("/System/Applications/Calendar.app", 0, 210_000_000)].map { AppUsage(path: $0.0, cpu: $0.1, memory: $0.2) }
            return (kind, model)
        }
        // The same height for every picture, so they line up side by side.
        let height = models.map { NSHostingView(rootView: StatPanelView(model: $0.1).padding(24)).fittingSize.height }.max() ?? 0
        for (kind, model) in models {
            for dark in [false, true] {
                let view = NSHostingView(rootView: StatPanelView(model: model).padding(24).frame(height: height, alignment: .top).background(Color.gray.opacity(0.4)))
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.isOpaque = false; window.backgroundColor = .clear
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: .now + 0.5)
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "panel-\(kind.rawValue)-\(dark ? "dark" : "light").png"))
            }
        }
    }
}
#endif
