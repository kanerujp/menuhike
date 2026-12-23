import Foundation

enum StatKind: String, CaseIterable, Codable {
    case network, cpu, gpu, memory, temperature
}

struct StatsReading: Equatable {
    var cpu: Double?, gpu: Double?, memory: Double?
    /// In °C.
    var temperature: Double?
    /// Bytes per second.
    var received: Double?, sent: Double?
}

struct StatsPoint: Equatable, Identifiable {
    let time: Date
    let reading: StatsReading
    var id: Date { time }
}

/// Reads only what is shown, every `interval` seconds.
@MainActor final class StatsSampler {
    static let interval: TimeInterval = 5, fastInterval: TimeInterval = 2, span: TimeInterval = 300
    /// Quicker while a panel is open.
    var isFast = false { didSet { if isFast != oldValue, timer != nil { schedule(after: isFast ? 0.5 : Self.interval) } } }
    private(set) var history: [StatsPoint] = []
    var onReading: (StatsReading) -> Void = { _ in }
    private(set) var kinds: Set<StatKind> = []
    private var timer: Timer?
    private var ticks: SystemStats.CPUTicks?
    private var traffic: SystemStats.Traffic?, trafficTime: ContinuousClock.Instant?
    private var connections: ConnectionCounter?, connectionsTotal: UInt64 = 0

    func show(_ new: Set<StatKind>) {
        guard new != kinds else { return }
        kinds = new
        timer?.invalidate(); timer = nil
        ticks = nil; traffic = nil; trafficTime = nil
        if !new.contains(.network) { connections = nil }
        guard !new.isEmpty else { return }
        // CPU and network need two readings, so take the second one early instead of showing "–" for a whole interval.
        schedule(after: 1)
        sample()
    }

    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        let t = Timer(fire: .now + delay, interval: isFast ? Self.fastInterval : Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() { show([]) }

    private func sample() {
        var r = StatsReading()
        if kinds.contains(.cpu), let now = SystemStats.cpuTicks() {
            r.cpu = ticks.flatMap { SystemStats.cpuUsage(from: $0, to: now) }
            ticks = now
        }
        if kinds.contains(.gpu) { r.gpu = SystemStats.gpuUsage() }
        if kinds.contains(.memory) { r.memory = SystemStats.memoryUsage() }
        if kinds.contains(.temperature) { r.temperature = CPUTemperature.shared?.read() }
        if kinds.contains(.network), let now = SystemStats.interfaceTraffic() { sampleNetwork(now, into: &r) }
        let now = Date.now
        // The clock can also be set back.
        history.removeAll { $0.time < now - Self.span - Self.interval || $0.time >= now }
        history.append(StatsPoint(time: now, reading: r))
        onReading(r)
    }

    private func sampleNetwork(_ now: SystemStats.Traffic, into r: inout StatsReading) {
        let isDead = SystemStats.receiveCounterLooksDead(now)
        if isDead {
            if connections == nil { connections = ConnectionCounter(); connectionsTotal = 0 }
        } else { connections = nil }

        let time = ContinuousClock.now
        if let traffic, let trafficTime {
            let seconds = max(0.1, (time - trafficTime) / .seconds(1))
            r.sent = now.sent >= traffic.sent ? Double(now.sent - traffic.sent) / seconds : nil
            if let connections {
                let total = connections.total
                r.received = Double(total - min(total, connectionsTotal)) / seconds
                connectionsTotal = total
                connections.refresh()
            } else {
                r.received = !isDead && now.received >= traffic.received ? Double(now.received - traffic.received) / seconds : nil
            }
        }
        traffic = now; trafficTime = time
    }
}

nonisolated enum StatText {
    static func percent(_ value: Double?) -> String { value.flatMap { $0.isFinite ? "\(Int(($0 * 100).rounded()))%" : nil } ?? "–" }

    static func degrees(_ value: Double?) -> String { value.flatMap { $0.isFinite ? "\(Int($0.rounded()))°" : nil } ?? "–" }

    /// Memory sizes, in the units macOS uses for memory (1 GB = 1024 MB).
    static func bytes(_ bytes: Double) -> String {
        let mb = max(0, bytes) / 1_048_576
        return mb < 999.5 ? "\(Int(mb.rounded())) MB" : String(format: "%.1f GB", mb / 1024)
    }

    /// Short and steady: whole KB below 1 MB, one decimal up to 100 MB.
    static func rate(_ bytes: Double?) -> String {
        guard let bytes, bytes.isFinite else { return "–" }
        let kb = bytes / 1000
        if kb < 999.5 { return "\(Int(kb.rounded())) KB/s" }
        let mb = kb / 1000
        return mb < 99.95 ? String(format: "%.1f MB/s", mb) : "\(Int(mb.rounded())) MB/s"
    }
}
