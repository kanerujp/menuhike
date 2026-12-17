// Own-domain test: does a running app pick up a new NSStatusItemSpacing? Never touches the global setting.
import AppKit
let a = NSApplication.shared; a.setActivationPolicy(.accessory)
var i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.button!.title = "間"
func show(_ s: String) { print(s, "value", UserDefaults.standard.object(forKey: "NSStatusItemSpacing") ?? "nil", "width", i.button!.window?.frame.width ?? -1); fflush(stdout) }
var steps: [(Double, () -> Void)] = [(2, { show("start") }), (9, { show("value changed") }), (17, { show("switch off") }), (25, { show("switch on again"); exit(0) })]
for s in steps { DispatchQueue.main.asyncAfter(deadline: .now() + s.0, execute: s.1) }
a.run()
