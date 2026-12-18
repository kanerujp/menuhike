import AppKit

extension SystemIcon {
    var name: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .bluetooth: "Bluetooth"
        case .airDrop: "AirDrop"
        case .battery: String(localized: "Battery")
        case .focus: String(localized: "Focus")
        case .sound: String(localized: "Sound")
        case .display: String(localized: "Display")
        case .screenMirroring: String(localized: "Screen Mirroring")
        case .nowPlaying: String(localized: "Now Playing")
        case .stageManager: String(localized: "Stage Manager")
        case .keyboardBrightness: String(localized: "Keyboard Brightness")
        case .userSwitcher: String(localized: "Fast User Switching")
        case .hearing: String(localized: "Hearing")
        case .accessibilityShortcuts: String(localized: "Accessibility Shortcuts")
        case .musicRecognition: String(localized: "Music Recognition")
        case .inputMenu: String(localized: "Input Menu")
        case .timeMachine: "Time Machine"
        case .weather: String(localized: "Weather")
        // Found only in the settings: "SomeModule" reads as "Some Module".
        default: key.replacing(/([a-z])([A-Z])/) { "\($0.output.1) \($0.output.2)" }
        }
    }

    func row(isOff: Bool) -> AppRow { AppRow(id: id, name: name, icon: image, isRunning: true, isOffInSystem: isOff) }

    private var look: (symbol: String, color: NSColor) {
        switch self {
        case .wifi: ("wifi", .systemBlue)
        case .bluetooth: ("", .systemBlue)
        case .airDrop: ("dot.radiowaves.left.and.right", .systemBlue)
        case .battery: ("battery.100percent", .systemGreen)
        case .focus: ("moon.fill", .systemIndigo)
        case .sound: ("speaker.wave.2.fill", .systemPink)
        case .display: ("sun.max.fill", .systemBlue)
        case .screenMirroring: ("rectangle.on.rectangle", .systemBlue)
        case .nowPlaying: ("play.fill", .systemPink)
        case .stageManager: ("squares.leading.rectangle", .systemGray)
        case .keyboardBrightness: ("light.max", .systemGray)
        case .userSwitcher: ("person.crop.circle", .systemGray)
        case .hearing: ("ear", .systemBlue)
        case .accessibilityShortcuts: ("accessibility", .systemBlue)
        case .musicRecognition: ("music.note", .systemBlue)
        case .inputMenu: ("keyboard", .systemGray)
        case .timeMachine: ("clock.arrow.circlepath", .systemGreen)
        case .weather: ("cloud.sun.fill", .systemCyan)
        default: ("square.grid.2x2", .systemGray)
        }
    }

    /// A tile about the size of an app icon, since these icons have none of their own.
    private var image: NSImage {
        let color = look.color
        let symbol = self == .bluetooth ? NSImage(named: NSImage.bluetoothTemplateName) : NSImage(systemSymbolName: look.symbol, accessibilityDescription: nil)
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 6, dy: 6), xRadius: 13, yRadius: 13).fill()
            guard let symbol else { return true }
            let scale = 32 / max(symbol.size.width, symbol.size.height), size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            let white = NSImage(size: size, flipped: false) { r in
                symbol.draw(in: r); NSColor.white.set(); r.fill(using: .sourceIn); return true
            }
            white.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
    }
}
