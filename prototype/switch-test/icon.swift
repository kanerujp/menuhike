import AppKit
let a=NSApplication.shared; a.setActivationPolicy(.accessory)
let i=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength); i.button!.title=Bundle.main.object(forInfoDictionaryKey:"MHTitle") as? String ?? "?"
DispatchQueue.main.asyncAfter(deadline:.now()+1800){exit(0)}
a.run()
