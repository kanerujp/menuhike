// Can an app seat its own icon at the far left by seeding AppKit's preferred position? Touches only its own defaults.
import AppKit
let seed = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) : nil
let key = "NSStatusItem Preferred Position MHOrder"
if let seed { UserDefaults.standard.set(seed, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
let a = NSApplication.shared; a.setActivationPolicy(.accessory)
let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
i.autosaveName = "MHOrder"; i.button!.title = "順"
DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
    let w = i.button!.window!
    print("seed", seed ?? -1, "x", w.frame.minX, "screen", w.screen?.frame.width ?? -1, "stored", UserDefaults.standard.object(forKey: key) ?? "nil"); exit(0)
}
a.run()
