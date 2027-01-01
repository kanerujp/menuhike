import Foundation

/// Whether macOS opens Menu Hike at login.
protocol LoginItem {
    var isOn: Bool { get }
    func turnOff() throws
}

/// Takes back what stays on the Mac after Menu Hike quits. The hidden icons aren't here, because quitting always puts them back.
enum UndoEverything {
    enum Part: CaseIterable { case order, spacing, login }

    /// Tries every part, even if another one fails, and returns those that couldn't be undone. Running it again is harmless.
    static func run(order: OrderController?, spacing: SpacingStore?, login: LoginItem) -> Set<Part> {
        var failed: Set<Part> = []
        do {
            // An icon the user dragged meanwhile goes back to where they put it.
            try order?.noteMoves()
            try order?.restore()
        } catch { failed.insert(.order) }
        if let spacing, Spacing.current(spacing) != Spacing.standard, !Spacing.set(Spacing.standard, in: spacing) { failed.insert(.spacing) }
        if login.isOn {
            try? login.turnOff()
            if login.isOn { failed.insert(.login) }
        }
        return failed
    }
}
