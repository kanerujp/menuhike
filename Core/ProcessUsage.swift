import Foundation

struct AppUsage: Equatable, Identifiable {
    /// The app bundle, or the program itself when it isn't part of an app.
    let path: String
    /// Share of the whole Mac's CPU, 0...1. nil until there are two samples.
    var cpu: Double?
    var memory: UInt64
    var id: String { path }
}

/// What each app uses, its helpers included. macOS only tells about the user's own processes without extra rights.
nonisolated enum ProcessUsage {
    struct Sample { var cpuSeconds: Double; var memory: UInt64; var owner: String }

    static func sample() -> [pid_t: Sample] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var result: [pid_t: Sample] = [:]
        for pid in pids.prefix(max(0, count)) where pid > 0 {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard ok == 0, let path = path(responsible(pid)) ?? path(pid) else { continue }
            result[pid] = Sample(cpuSeconds: Double(info.ri_user_time + info.ri_system_time) * secondsPerTick,
                                 memory: info.ri_phys_footprint, owner: owner(of: path))
        }
        return result
    }

    static func apps(from old: [pid_t: Sample]?, to new: [pid_t: Sample], seconds: Double, cores: Int) -> [AppUsage] {
        var apps: [String: AppUsage] = [:]
        for (pid, now) in new {
            var app = apps[now.owner] ?? AppUsage(path: now.owner, cpu: old == nil ? nil : 0, memory: 0)
            app.memory += now.memory
            // A lower count means the number was reused by another process.
            if let before = old?[pid], now.cpuSeconds >= before.cpuSeconds, seconds > 0 {
                app.cpu = (app.cpu ?? 0) + (now.cpuSeconds - before.cpuSeconds) / seconds / Double(cores)
            }
            apps[now.owner] = app
        }
        return Array(apps.values)
    }

    /// The outermost app a program sits in, so a browser's helpers count as the browser.
    static func owner(of path: String) -> String {
        guard let end = path.range(of: ".app/") else { return path }
        return String(path[..<path.index(before: end.upperBound)])
    }

    private static let secondsPerTick: Double = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return Double(t.numer) / Double(max(1, t.denom)) / 1e9
    }()

    private static func path(_ pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(decoding: buffer.prefix(Int(n)), as: UTF8.self) : nil
    }

    /// Web pages and the like run in shared system helpers; this tells which app they work for.
    private static func responsible(_ pid: pid_t) -> pid_t {
        guard let ask else { return pid }
        let r = ask(pid)
        return r > 0 ? r : pid
    }
    private typealias Ask = @convention(c) (pid_t) -> pid_t
    private static let ask: Ask? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Ask.self) }
}
