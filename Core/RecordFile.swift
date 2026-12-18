import Foundation

/// A record of what Menu Hike changed, kept twice. Both copies are written before any setting is,
/// so if one can't be read the other still says how to put everything back.
///
/// The spare copy is always written first, so when the two differ it is the newer one. Records only ever grow before a
/// setting is changed and shrink after it, so the newer one is the safe one.
struct RecordFile<Value: Codable & Equatable> {
    let url: URL
    var spare: URL { url.deletingPathExtension().appendingPathExtension("copy.json") }
    private var asides: [URL] { [url, spare].map { $0.appendingPathExtension("damaged") } }

    /// `isLost` when there was a record and neither copy can be used, now or on an earlier launch the user wasn't told
    /// about. It is set aside, not guessed at or written over, until `forgetLoss`.
    func read() -> (value: Value?, isLost: Bool) {
        let files = FileManager.default
        func load(_ copy: URL) -> Value? { (try? Data(contentsOf: copy)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } }
        let main = load(url), second = load(spare)
        if let value = second ?? main {
            // Put the two back in step, so that later one alone is enough again.
            if second != main { try? write(value) }
            return (value, isLost)
        }
        for (copy, aside) in zip([url, spare], asides) where files.fileExists(atPath: copy.path) {
            try? files.removeItem(at: aside)
            try? files.moveItem(at: copy, to: aside)
        }
        return (nil, isLost)
    }

    var isLost: Bool { asides.contains { FileManager.default.fileExists(atPath: $0.path) } }

    /// Call once the user has been told. The damaged copies are kept beside it, for looking into.
    func forgetLoss() {
        for aside in asides where FileManager.default.fileExists(atPath: aside.path) {
            let seen = aside.appendingPathExtension("seen")
            try? FileManager.default.removeItem(at: seen)
            try? FileManager.default.moveItem(at: aside, to: seen)
        }
    }

    func write(_ value: Value) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(value)
            try data.write(to: spare, options: .atomic)
            try data.write(to: url, options: .atomic)
        } catch { throw HideError.journalNotSaved }
    }
}
