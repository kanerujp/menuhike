// Prototype: moves ONLY the test icon 「順」 by changing its one entry in the menu bar order. Every other entry is kept as it is.
import AppKit
let run = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/menuhike/prototype/order-move/run")
let want = NSHomeDirectory() + "/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist"
let domain = String(want.dropLast(6)) as CFString, table = "TrailingItemPreferredPositions" as CFString
var text = ""
func log(_ s: String) { text += String(format: "%.1f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 10000)) + s + "\n"; try? text.write(to: run.appending(path: "log.txt"), atomically: true, encoding: .utf8) }
func read() -> [String: Any]? { CFPreferencesAppSynchronize(domain); return CFPreferencesCopyAppValue(table, domain) as? [String: Any] }
func wait(_ s: Double) { RunLoop.current.run(until: .now + s) }
let app = NSApplication.shared
app.setActivationPolicy(.regular); app.finishLaunching(); app.activate(ignoringOtherApps: true)
let p = NSOpenPanel()
p.message = "com.apple.MenuBar.plist を選んで「許可」を押してください。テスト用アイコン「順」だけを動かします。"
p.prompt = "許可"; p.directoryURL = URL(fileURLWithPath: want).deletingLastPathComponent()
p.canChooseDirectories = false; p.showsHiddenFiles = true
guard p.runModal() == .OK, let u = p.url else { log("cancelled"); exit(0) }
guard u.standardizedFileURL.path == want else { log("different file"); exit(0) }
do { try Data(contentsOf: u).write(to: run.appending(path: "backup-\(Int(Date().timeIntervalSince1970)).plist")) } catch { log("backup failed"); exit(0) }
app.setActivationPolicy(.accessory)
guard let first = read(), first.count > 10 else { log("cannot read"); exit(0) }
let key = first.keys.first { $0.contains("MHOrder::") } ?? "status:MHOrder::MHOrder"
let original = first[key]
log("key \(key) original \(original ?? "none") entries \(first.count)")
func set(_ v: Any?) {
    guard var t = read(), t.count > 10 else { log("unreadable, not written"); return }
    let before = t; t[key] = v
    CFPreferencesSetAppValue(table, t as CFDictionary, domain)
    let ok = CFPreferencesAppSynchronize(domain); wait(4)
    let after = read() ?? [:]
    let others = Set(before.keys).union(after.keys).filter { $0 != key && (before[$0] as? Double) != (after[$0] as? Double) }
    log("set \(v ?? "none") sync=\(ok) now=\(after[key] ?? "none") others changed=\(others.sorted())")
}
set(5000.0); set(1.0); set(5000.0); set(original)
log("done"); exit(0)
