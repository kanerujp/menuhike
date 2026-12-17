import Foundation

/// A record of what Menu Hike changed, kept twice. Both copies are written before any setting is,
/// so if one can't be read the other still says how to put everything back.
struct RecordFile<Value: Codable> {
    let url: URL
    var spare: URL { url.deletingPathExtension().appendingPathExtension("copy.json") }

    /// `isLost` when there was a record and neither copy can be used. It is set aside, not guessed at or written over.
    func read() -> (value: Value?, isLost: Bool) {
        let files = FileManager.default, copies = [url, spare].filter { files.fileExists(atPath: $0.path) }
        for copy in copies {
            if let data = try? Data(contentsOf: copy), let value = try? JSONDecoder().decode(Value.self, from: data) { return (value, false) }
        }
        for copy in copies {
            let aside = copy.appendingPathExtension("damaged")
            try? files.removeItem(at: aside)
            try? files.moveItem(at: copy, to: aside)
        }
        return (nil, !copies.isEmpty)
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
