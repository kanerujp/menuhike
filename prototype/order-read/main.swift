// Prototype: READ ONLY. The user picks the menu bar order file once; a copy is saved to run/ for study. Never writes to the original.
import AppKit
let run = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/menuhike/prototype/order-read/run")
let folder = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Group Containers/com.apple.MenuBar")
func log(_ s: String) { try? (s + "\n").write(to: run.appending(path: "log.txt"), atomically: true, encoding: .utf8) }
let app = NSApplication.shared
app.setActivationPolicy(.regular); app.finishLaunching(); app.activate(ignoringOtherApps: true)
Timer.scheduledTimer(withTimeInterval: 1800, repeats: false) { _ in log("timeout"); exit(0) }.tolerance = 1
let p = NSOpenPanel()
p.message = "並び順のファイル（com.apple.MenuBar の .plist）を選んで「許可」を押してください。読むだけで、書き換えません。"
p.prompt = "許可"; p.directoryURL = folder.appending(path: "Library/Preferences")
p.canChooseDirectories = false; p.allowsMultipleSelection = false; p.showsHiddenFiles = true
guard p.runModal() == .OK, let u = p.url else { log("cancelled"); exit(0) }
guard u.standardizedFileURL.path.hasPrefix(folder.path + "/"), u.pathExtension == "plist" else { log("different file"); exit(0) }
do { try Data(contentsOf: u).write(to: run.appending(path: "order.plist")); log("ok \(u.path)") } catch { log("failed \(error.localizedDescription)") }
exit(0)
