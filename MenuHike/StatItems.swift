import AppKit

extension StatKind {
    /// In the order they appear in the settings window.
    static let ordered: [StatKind] = [.cpu, .gpu, .memory, .temperature, .network]
    var label: String {
        switch self { case .cpu: "CPU"; case .gpu: "GPU"; case .memory: "MEM"; case .temperature: "TMP"; case .network: "NET" }
    }
    var title: String {
        switch self { case .cpu: "CPU"; case .gpu: "GPU"; case .memory: String(localized: "Memory"); case .temperature: String(localized: "CPU Temperature"); case .network: String(localized: "Network") }
    }
    /// Not every Mac gives a temperature.
    var isAvailable: Bool { self != .temperature || CPUTemperature.shared != nil }
    var explanation: String {
        switch self {
        case .cpu: String(localized: "How busy the Mac’s CPU is")
        case .gpu: String(localized: "How busy the GPU is")
        case .memory: String(localized: "Share of memory in use")
        case .temperature: String(localized: "Average of the CPU cores, in °C")
        case .network: String(localized: "Sending speed above, receiving speed below")
        }
    }
}

/// Draws a number the way it appears in the menu bar. Template images, so macOS picks the colour.
enum StatDrawing {
    private static let height: CGFloat = 22

    static func image(_ kind: StatKind, _ r: StatsReading) -> NSImage {
        switch kind {
        case .cpu: number(kind.label, StatText.percent(r.cpu), room: "88%")
        case .gpu: number(kind.label, StatText.percent(r.gpu), room: "88%")
        case .memory: number(kind.label, StatText.percent(r.memory), room: "88%")
        case .temperature: number(kind.label, StatText.degrees(r.temperature), room: "88°")
        case .network: network(r)
        }
    }

    private static func text(_ s: String, _ font: NSFont) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.black])
    }

    /// Small label over the number. The width holds two digits and grows only for three, so neighbours stay put.
    private static func number(_ label: String, _ value: String, room: String) -> NSImage {
        let big = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let top = text(label, .systemFont(ofSize: 8.5, weight: .medium))
        // The % is a unit, so it is as small as the KB/s beside it.
        func line(_ s: String) -> NSAttributedString {
            guard s.hasSuffix("%") else { return text(s, big) }
            let all = NSMutableAttributedString(attributedString: text(String(s.dropLast()), big))
            all.append(text("%", .systemFont(ofSize: 9, weight: .medium)))
            return all
        }
        let bottom = line(value)
        let width = ceil(max(top.size().width, bottom.size().width, line(room).size().width))
        return draw(width) {
            top.draw(at: NSPoint(x: 0, y: 12))
            bottom.draw(at: NSPoint(x: 0, y: -1))
        }
    }

    private static func network(_ r: StatsReading) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let up = text(StatText.rate(r.sent), font), down = text(StatText.rate(r.received), font)
        let arrows = [text("↑", font), text("↓", font)]
        let numbers = ceil(max(up.size().width, down.size().width, text("888 KB/s", font).size().width))
        let width = ceil(arrows[0].size().width) + 2 + numbers
        return draw(width) {
            for (line, y) in [(up, 10.5), (down, 0)] { line.draw(at: NSPoint(x: width - line.size().width, y: y)) }
            arrows[0].draw(at: NSPoint(x: 0, y: 10.5)); arrows[1].draw(at: NSPoint(x: 0, y: 0))
        }
    }

    private static func draw(_ width: CGFloat, _ body: () -> Void) -> NSImage {
        // Drawn once into pixels: the menu bar asks for the image several times per change.
        let size = NSSize(width: width, height: height), image = NSImage(size: size)
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width) * 2, pixelsHigh: Int(height) * 2, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            body()
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }
}

/// One menu bar item per number, so each can be ⌘-dragged where the user wants it.
final class StatItems: NSObject {
    var onSettings: () -> Void = {} { didSet { panel.onSettings = onSettings } }
    var showsExternalAddress = true { didSet { panel.showsExternalAddress = showsExternalAddress } }
    var look = Look.system { didSet { panel.look = look } }
    var spacing = Spacing.standard { didSet { items.values.forEach { $0.fit(spacing) } } }
    private let sampler = StatsSampler()
    private lazy var panel = StatPanel(sampler: sampler)
    private var items: [StatKind: NSStatusItem] = [:]
    /// What each item says now. Redrawing an item is the costly part, so it only happens when this changes.
    private var spoken: [StatKind: String] = [:]

    override init() {
        super.init()
        sampler.onReading = { [weak self] in self?.update($0) }
    }

    func show(_ chosen: Set<StatKind>) {
        let kinds = chosen.filter(\.isAvailable)
        // New items appear at the left, so make them in reverse to read CPU, GPU, MEM, TMP, NET.
        for kind in StatKind.ordered.reversed() {
            if kinds.contains(kind), items[kind] == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "MenuHike.\(kind.rawValue)"
                item.button?.target = self
                item.button?.action = #selector(click(_:))
                item.button?.image = StatDrawing.image(kind, StatsReading())
                item.fit(spacing)
                items[kind] = item
            }
            items[kind]?.isVisible = kinds.contains(kind)
        }
        sampler.show(kinds)
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        guard let kind = items.first(where: { $0.value.button === sender })?.key else { return }
        panel.toggle(kind, from: sender)
    }

    private func update(_ r: StatsReading) {
        panel.update()
        for (kind, item) in items where sampler.kinds.contains(kind) {
            let text = switch kind {
            case .cpu: "CPU \(StatText.percent(r.cpu))"
            case .gpu: "GPU \(StatText.percent(r.gpu))"
            case .memory: String(localized: "Memory \(StatText.percent(r.memory))")
            case .temperature: String(localized: "CPU temperature \(StatText.degrees(r.temperature))")
            case .network: String(localized: "Sending \(StatText.rate(r.sent)), receiving \(StatText.rate(r.received))")
            }
            guard spoken[kind] != text else { continue }
            spoken[kind] = text
            item.button?.image = StatDrawing.image(kind, r)
            item.fit(spacing)
            item.button?.setAccessibilityLabel(text)
        }
    }
}
