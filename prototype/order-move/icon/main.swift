// Test icon 「順」: logs where it sits whenever that changes.
import AppKit
let out = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/menuhike/prototype/order-move/run/icon.txt")
let a = NSApplication.shared; a.setActivationPolicy(.accessory)
let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
i.autosaveName = "MHOrder"; i.button!.title = "順"
var last = "", lines = ""
let start = Date()
Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
    guard let w = i.button?.window, let s = w.screen else { return }
    let now = "fromRight=\(s.frame.maxX - w.frame.maxX) screen=\(s.frame.width)"
    if now != last { last = now; lines += String(format: "%.1f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 10000)) + now + "\n"; try? lines.write(to: out, atomically: true, encoding: .utf8) }
}
Timer.scheduledTimer(withTimeInterval: 1800, repeats: false) { _ in exit(0) }
a.run()
