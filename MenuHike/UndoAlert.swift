import AppKit

enum UndoAlert {
    static func ask() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Undo everything and quit?")
        alert.informativeText = String(localized: "The icons you hid and the order of the icons go back to how they were. The spacing goes back to the macOS standard, and Menu Hike no longer opens at login.\n\nIf the spacing changes, Wi-Fi and the other icons of macOS disappear for a moment. Other apps change the next time you open them.\n\nYour choices in Menu Hike are kept.")
        alert.addButton(withTitle: String(localized: "Undo and Quit"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    static func details(_ failed: Set<UndoEverything.Part>) -> String {
        let parts = UndoEverything.Part.allCases.filter(failed.contains).map { part in
            switch part {
            case .order: String(localized: "Order: hold ⌘ and drag the icons.")
            case .spacing: String(localized: "Spacing: choose “Use Standard” in the settings, then Apply.")
            case .login: String(localized: "Login: turn off Menu Hike in System Settings › General › Login Items.")
            }
        }
        return (parts + [String(localized: "Menu Hike is still open, so you can also try again.")]).joined(separator: "\n")
    }
}
