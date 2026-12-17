// Prototype: reads and writes one value (trackedApplications) in the macOS menu bar app list.
// The user picks the file once. Every write first checks that the list is still what we last saw.
import AppKit
let dir=URL(fileURLWithPath:NSHomeDirectory()+"/Developer/menuhike/prototype/switch-test")
let run=dir.appendingPathComponent("run")
let want=NSHomeDirectory()+"/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist"
let domain=String(want.dropLast(6)) as CFString, key="trackedApplications" as CFString
func log(_ s:String){let l=s+"\n";let u=run.appendingPathComponent("log.txt");if let h=try? FileHandle(forWritingTo:u){h.seekToEndOfFile();h.write(l.data(using:.utf8)!);try? h.close()}else{try? l.write(to:u,atomically:true,encoding:.utf8)}}
func current()->CFPropertyList?{CFPreferencesAppSynchronize(domain);return CFPreferencesCopyAppValue(key,domain)}
func pack(_ v:CFPropertyList)->Data?{try? PropertyListSerialization.data(fromPropertyList:["v":v],format:.binary,options:0)}
func load(_ n:String)->CFPropertyList?{guard let d=try? Data(contentsOf:run.appendingPathComponent(n)),let p=try? PropertyListSerialization.propertyList(from:d,options:[],format:nil) as? [String:Any] else{return nil};return p["v"] as CFPropertyList?}
func handle(_ c:String){
 switch c{
 case "read":
  guard let v=current(),let d=pack(v) else{log("read: no value");return}
  try? d.write(to:run.appendingPathComponent("current.plist"));log("read: ok type=\(CFCopyTypeIDDescription(CFGetTypeID(v))!)")
 case "write":
  guard let exp=load("expected.plist"),let new=load("new.plist"),let cur=current() else{log("write: missing input");return}
  guard CFEqual(exp,cur) else{log("write: refused, list changed");return}
  guard CFGetTypeID(new)==CFGetTypeID(cur) else{log("write: refused, type differs");return}
  CFPreferencesSetAppValue(key,new,domain);log("write: sync=\(CFPreferencesAppSynchronize(domain))")
 case "quit": log("quit");exit(0)
 default: log("unknown \(c)")}
}
let app=NSApplication.shared;app.setActivationPolicy(.regular);app.finishLaunching();app.activate(ignoringOtherApps:true)
let p=NSOpenPanel();p.title="Menu Hike テスト";p.message="このファイルを選んで「許可」を押してください：group.com.apple.controlcenter.plist";p.prompt="許可"
p.directoryURL=URL(fileURLWithPath:want).deletingLastPathComponent();p.canChooseDirectories=false;p.allowsMultipleSelection=false;p.showsHiddenFiles=true
guard p.runModal() == .OK,let u=p.url else{log("picker: cancelled");exit(0)}
guard u.standardizedFileURL.path==want else{log("picker: different file");exit(0)}
do{let f=DateFormatter();f.dateFormat="yyyyMMdd-HHmmss";let b=dir.appendingPathComponent("backup/controlcenter-\(f.string(from:Date())).plist");try Data(contentsOf:u).write(to:b);log("picker: ok, backup \(b.lastPathComponent)")}catch{log("backup failed: \(error.localizedDescription)");exit(0)}
app.setActivationPolicy(.accessory);handle("read")
let cmd=run.appendingPathComponent("cmd")
Timer.scheduledTimer(withTimeInterval:0.3,repeats:true){_ in guard let c=try? String(contentsOf:cmd,encoding:.utf8) else{return};try? FileManager.default.removeItem(at:cmd);handle(c.trimmingCharacters(in:.whitespacesAndNewlines))}
Timer.scheduledTimer(withTimeInterval:1800,repeats:false){_ in log("timeout");exit(0)}
app.run()
