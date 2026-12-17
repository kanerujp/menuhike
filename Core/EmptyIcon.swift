import Foundation

/// An empty menu bar icon, used to leave a gap between others.
struct EmptyIcon: Equatable, Identifiable {
    static let widths = 4...64, step = 4, limit = 5

    /// Also names the icon, so macOS remembers where the user put it.
    let id: Int
    var width = 16

    /// nil when there are already as many as allowed.
    static func next(after spacers: [EmptyIcon]) -> EmptyIcon? {
        (1...limit).first { id in !spacers.contains { $0.id == id } }.map { EmptyIcon(id: $0) }
    }

    static func decode(_ saved: [[Int]]) -> [EmptyIcon] {
        var found: [EmptyIcon] = []
        for pair in saved where pair.count == 2 && (1...limit).contains(pair[0]) && !found.contains(where: { $0.id == pair[0] }) {
            found.append(EmptyIcon(id: pair[0], width: min(max(pair[1], widths.lowerBound), widths.upperBound)))
        }
        return found
    }

    static func encode(_ spacers: [EmptyIcon]) -> [[Int]] { spacers.map { [$0.id, $0.width] } }
}
