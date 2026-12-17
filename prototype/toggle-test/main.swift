// Prototype: "m" in the menu bar. Click = hide / show Google Drive's icon.
// Changes only isAllowed of `targets` in the macOS menu bar app list.
// A journal is written before hiding, so a crash can be undone at the next launch.
import AppKit
import UniformTypeIdentifiers

let targets = ["com.google.drivefs"]
let state = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/menuhike/prototype/toggle-test/state")
let journal = state.appendingPathComponent("hidden.json")
let file = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist"
let domain = String(file.dropLast(6)) as CFString, key = "trackedApplications" as CFString

func log(_ s: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
    let u = state.appendingPathComponent("log.txt")
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    else { try? Data(line.utf8).write(to: u) }
}

/// Pure function: returns the new list and the ids that actually changed. nil = unknown format.
func switched(_ data: Data, ids: [String], to on: Bool) -> (Data, [String])? {
    guard var list = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any],
          list.count % 2 == 0 else { return nil }
    var changed: [String] = []
    for i in stride(from: 0, to: list.count, by: 2) {
        guard let k = list[i] as? [String: Any], let b = k["bundle"] as? [String: Any],
              let id = b["_0"] as? String, ids.contains(id) else { continue }
        guard var v = list[i + 1] as? [String: Any], let now = v["isAllowed"] as? Bool else { return nil }
        if now != on { v["isAllowed"] = on; list[i + 1] = v; changed.append(id) }
    }
    guard let out = try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0) else { return nil }
    return (out, changed)
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--selftest" {
    let d = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
    let all = try! PropertyListSerialization.propertyList(from: d, format: nil) as! [String: Any]
    let src = all["trackedApplications"] as! Data
    let (off, c1) = switched(src, ids: targets, to: false)!, (on, c2) = switched(off, ids: targets, to: true)!
    let arr = { (x: Data) in try! PropertyListSerialization.propertyList(from: x, format: nil) as! NSArray }
    let diff = (0..<arr(src).count).filter { !(arr(src)[$0] as AnyObject).isEqual(arr(off)[$0]) }
    print("off:", c1, "differing entries:", diff.count, "on:", c2, "round trip same:", arr(src) == arr(on),
          "garbage rejected:", switched(Data("x".utf8), ids: targets, to: true) == nil)
    exit(0)
}

func current() -> Data? { CFPreferencesAppSynchronize(domain); return CFPreferencesCopyAppValue(key, domain) as? Data }
func store(_ d: Data) -> Bool {
    CFPreferencesSetAppValue(key, d as CFData, domain)
    return CFPreferencesAppSynchronize(domain)
}
// Test hook: switches one of my own test icons only (test.menuhike.*), then exits.
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--flip", CommandLine.arguments[2].hasPrefix("test.menuhike.") {
    let id = CommandLine.arguments[2], on = CommandLine.arguments[3] == "on"
    if let c = current(), let (n, ch) = switched(c, ids: [id], to: on) { log("flip \(id) on=\(on) changed=\(ch) stored=\(ch.isEmpty ? false : store(n))") } else { log("flip: no access") }
    exit(0)
}
func journaled() -> [String] { (try? JSONDecoder().decode([String].self, from: Data(contentsOf: journal))) ?? [] }

/// Same canvas (20 x 16) for both states, so neighbours never move. active = the outlined m.
/// The outline is a 1 pt stroke centred on the shape: 0.5 pt outside, 0.5 pt inside.
func markImage(_ mark: NSImage, outline: NSImage? = nil) -> NSImage {
    let size = NSSize(width: 20, height: 16)
    let img = NSImage(size: size, flipped: false) { _ in
        func put(_ i: NSImage, _ op: NSCompositingOperation) {
            i.draw(in: NSRect(x: (size.width - i.size.width) / 2, y: (size.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: op, fraction: 1)
        }
        if let outline { put(outline, .sourceOver) } else { put(mark, .sourceOver) }
        return true
    }
    img.isTemplate = true; return img
}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--preview" {
    let mark = NSImage(contentsOfFile: CommandLine.arguments[2])!
    let outline = NSImage(contentsOfFile: URL(fileURLWithPath: CommandLine.arguments[2]).deletingLastPathComponent().appendingPathComponent("menubar-m-outline.svg").path)!
    let k = CGFloat(Double(ProcessInfo.processInfo.environment["SCALE"] ?? "10")!), w: CGFloat = 20
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((w * 2 + 30) * k), pixelsHigh: Int(52 * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w * 2 + 30, height: 52)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    for (row, c) in [(NSColor.white, NSColor(white: 0.15, alpha: 1)), (NSColor.black, NSColor(white: 0.93, alpha: 1))].enumerated() {
        c.1.setFill(); NSRect(x: 0, y: row * 26, width: 200, height: 26).fill()
        for (i, a) in [false, true].enumerated() {
            let src = markImage(mark, outline: a ? outline : nil)
            let tinted = NSImage(size: src.size, flipped: false) { r in src.draw(in: r); c.0.set(); r.fill(using: .sourceIn); return true }
            tinted.draw(at: NSPoint(x: 10 + CGFloat(i) * (w + 10), y: CGFloat(row * 26 + 5)), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[3])); exit(0)
}

final class App: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    var term: DispatchSourceSignal?
    var plain: NSImage!, active: NSImage!
    var hidden: Bool { !journaled().isEmpty }

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGTERM, SIG_IGN)
        term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term?.setEventHandler { NSApp.terminate(nil) }; term?.resume()

        let direct = current() != nil
        log("launch: readable without picker = \(direct)")
        if !direct && !pick() { log("no access, quit"); NSApp.terminate(nil); return }
        if hidden { log("left hidden last time, restoring: \(show())") }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let mark = NSImage(contentsOf: Bundle.main.url(forResource: "menubar-m", withExtension: "svg")!)!
        let outline = NSImage(contentsOf: Bundle.main.url(forResource: "menubar-m-outline", withExtension: "svg")!)!
        plain = markImage(mark); active = markImage(mark, outline: outline)
        refresh()
        item.button!.setAccessibilityLabel("Menu Hike")
        item.button!.target = self; item.button!.action = #selector(click)
        item.button!.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Outlined while the hidden icons are showing, plain while they are tucked away.
    func refresh() {
        item.button!.image = hidden ? plain : active
        item.button!.setAccessibilityValue(hidden ? "隠しています" : "表示しています")
    }

    func pick() -> Bool {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        defer { NSApp.setActivationPolicy(.accessory) }
        let p = NSOpenPanel()
        p.message = "このファイルを選んで「許可」を押してください：group.com.apple.controlcenter.plist"
        p.prompt = "許可"; p.canChooseDirectories = false; p.showsHiddenFiles = true
        p.directoryURL = URL(fileURLWithPath: file).deletingLastPathComponent()
        guard p.runModal() == .OK, let u = p.url, u.standardizedFileURL.path == file else { return false }
        guard let d = try? Data(contentsOf: u) else { return false }
        do { try d.write(to: state.appendingPathComponent("backup/before-\(Int(Date().timeIntervalSince1970)).plist")) } catch { return false }
        log("picked, backup saved"); return current() != nil
    }

    @objc func click() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let m = NSMenu(); m.addItem(withTitle: "元に戻して終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
            item.menu = m; item.button!.performClick(nil); item.menu = nil; return
        }
        let was = hidden, ok = was ? show() : hide()
        log("click: \(was ? "show" : "hide") ok=\(ok)")
        if !ok { NSSound.beep() }
        refresh()
    }

    func hide() -> Bool {
        guard let cur = current(), let (new, ids) = switched(cur, ids: targets, to: false), !ids.isEmpty else { return false }
        do { try JSONEncoder().encode(ids).write(to: journal, options: .atomic) } catch { return false }
        guard store(new), let after = current(), switched(after, ids: ids, to: false)?.1.isEmpty == true else { _ = show(); return false }
        return true
    }
    func show() -> Bool {
        let ids = journaled(); if ids.isEmpty { return true }
        guard let cur = current(), let (new, changed) = switched(cur, ids: ids, to: true) else { return false }
        if !changed.isEmpty {
            guard store(new), let after = current(), switched(after, ids: ids, to: true)?.1.isEmpty == true else { return false }
        }
        try? FileManager.default.removeItem(at: journal); return true
    }
    func applicationWillTerminate(_ n: Notification) { log("quit: restored=\(show())") }
}
let app = NSApplication.shared; let delegate = App()
app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
