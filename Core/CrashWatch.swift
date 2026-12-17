import Foundation

/// Notices when Menu Hike ends without putting the icons back.
///
/// A small shell waits on a pipe that closes when Menu Hike ends, however that happens. After a crash it opens
/// Menu Hike again. After a force quit it only has the icons put back, because the user wanted the app gone.
nonisolated enum CrashWatch {
    static let reopened = "--after-crash", restoreOnly = "--restore"

    private static nonisolated(unsafe) var pipeEnd: Int32 = -1
    /// Whether the shell is there to notice. Without it, nothing puts the icons back after a force quit.
    static var isRunning: Bool { pipeEnd >= 0 }
    private static let script = """
        end=$(/bin/cat)
        case $end in *q*) exit;; *c*) how=\(reopened);; *) how=\(restoreOnly);; esac
        /bin/sleep 1
        exec /usr/bin/open -n "$0" --args $how
        """

    @discardableResult
    static func start(app: String = Bundle.main.bundlePath) -> Bool {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return false }
        defer { close(ends[0]) }
        _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)
        // If the shell is gone, writing must fail quietly instead of ending the app.
        _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)

        var files: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&files); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&files, ends[0], 0)
        posix_spawn_file_actions_addopen(&files, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)
        var all = sigset_t()
        sigfillset(&all)
        posix_spawnattr_setsigdefault(&attributes, &all)
        // Its own session, so macOS doesn't end it together with the app.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF))

        func list(_ texts: [String]) -> [UnsafeMutablePointer<CChar>?] { texts.map { text in strdup(text) } + [nil] }
        var arguments = list(["/bin/sh", "-c", script, app])
        var environment = list(["PATH=/usr/bin:/bin", "HOME=\(NSHomeDirectory())"])
        defer { (arguments + environment).forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, "/bin/sh", &files, &attributes, &arguments, &environment) == 0 else { close(ends[1]); return false }
        pipeEnd = ends[1]
        catchCrashes()
        return true
    }

    /// Call when the app quits the ordinary way.
    static func endedNormally() { tell("q") }

    private static func tell(_ letter: Unicode.Scalar) {
        var byte = UInt8(ascii: letter)
        if pipeEnd >= 0 { _ = write(pipeEnd, &byte, 1) }
    }

    private static func catchCrashes() {
        // An endless recursion leaves no room on the ordinary stack.
        var spare = stack_t(ss_sp: malloc(65_536), ss_size: 65_536, ss_flags: 0)
        sigaltstack(&spare, nil)
        var action = sigaction()
        action.sa_flags = SA_ONSTACK
        action.__sigaction_u.__sa_handler = { number in
            CrashWatch.tell("c")
            // Then crash as usual, so macOS still writes its report.
            signal(number, SIG_DFL)
            raise(number)
        }
        for number in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] { sigaction(number, &action, nil) }
    }
}

/// Stops opening the app again when it keeps crashing.
nonisolated enum CrashLimit {
    static let most = 3, span: TimeInterval = 600

    static func adding(_ now: Date, to earlier: [Date]) -> [Date] {
        earlier.filter { $0 <= now && now.timeIntervalSince($0) < span } + [now]
    }

    static func isReached(_ crashes: [Date]) -> Bool { crashes.count >= most }
}

/// Held while Menu Hike runs. Two copies would fight over the same icons. macOS lets go of it however the app ends.
nonisolated enum OnlyCopy {
    private static nonisolated(unsafe) var file: Int32 = -1

    /// Waits a moment, in case the other copy is just quitting.
    static func claim(_ url: URL, patience: TimeInterval = 2) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let opened = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        // Not being able to make the file is no reason to refuse to start.
        guard opened >= 0 else { return true }
        let end = Date.now + patience
        while flock(opened, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK else { close(opened); return true }
            guard Date.now < end else { close(opened); return false }
            usleep(100_000)
        }
        file = opened
        return true
    }
}
