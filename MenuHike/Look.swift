import AppKit
import SwiftUI

/// Light or dark for Menu Hike's own windows. The menu bar itself always follows macOS.
enum Look: String, CaseIterable {
    case system, light, dark

    var title: LocalizedStringKey {
        switch self { case .system: "Match System"; case .light: "Light"; case .dark: "Dark" }
    }
    /// nil follows macOS.
    var appearance: NSAppearance? {
        switch self { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
}
