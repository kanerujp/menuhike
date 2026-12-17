// Own-domain test: does a running app pick up a new NSStatusItemSpacing? Never touches the global setting.
import AppKit
let a = NSApplication.shared; a.setActivationPolicy(.accessory)
var i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.button!.title = "間"
func show(_ s: String) { print(s, "value", UserDefaults.standard.object(forKey: "NSStatusItemSpacing") ?? "nil", "width", i.button!.window?.frame.width ?? -1); fflush(stdout) }
var steps: [(Double, () -> Void)] = [
 (2, { show("start") }), (5, { show("after value change") }),
 (6, { i.isVisible = false }), (7, { i.isVisible = true }), (9, { show("after own hide/show") }),
 (10, { i.button!.title = "間 " ; i.button!.title = "間" }), (11, { show("after redraw") }),
 (12, { NSStatusBar.system.removeStatusItem(i); i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.button!.title = "間" }), (14, { show("after recreate"); exit(0) })]
for s in steps { DispatchQueue.main.asyncAfter(deadline: .now() + s.0, execute: s.1) }
a.run()
