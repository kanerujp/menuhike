import Foundation

/// Counts the time since the hidden icons were last in use.
struct IdleCountdown {
    /// Seconds the user can choose. 0 means never.
    static let choices = [0, 5, 10, 30, 60]

    let delay: TimeInterval
    private var idleSince: TimeInterval

    init(delay: TimeInterval, now: TimeInterval) { self.delay = delay; idleSince = now }

    /// True once nothing has been in use for the whole delay. Any use starts the count again.
    mutating func isOver(now: TimeInterval, inUse: Bool) -> Bool {
        if inUse { idleSince = now }
        return now - idleSince >= delay
    }
}
