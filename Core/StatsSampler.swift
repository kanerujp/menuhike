import Foundation

enum StatKind: String, CaseIterable, Codable {
    case network, cpu, gpu, memory
}

struct StatsReading: Equatable {
    var cpu: Double?, gpu: Double?, memory: Double?
    /// Bytes per second.
    var received: Double?, sent: Double?
}

/// Reads only what is shown, every `interval` seconds.
@MainActor final class StatsSampler {
    static let interval: TimeInterval = 5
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
        let t = Timer(fire: .now + 1, interval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sample()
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
        if kinds.contains(.network), let now = SystemStats.interfaceTraffic() { sampleNetwork(now, into: &r) }
        onReading(r)
    }

    private func sampleNetwork(_ now: SystemStats.Traffic, into r: inout StatsReading) {
        if SystemStats.receiveCounterLooksDead(now) {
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
                r.received = now.received >= traffic.received ? Double(now.received - traffic.received) / seconds : nil
            }
        }
        traffic = now; trafficTime = time
    }
}

nonisolated enum StatText {
    static func percent(_ value: Double?) -> String { value.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }

    /// Short and steady: whole KB below 1 MB, one decimal up to 100 MB.
    static func rate(_ bytes: Double?) -> String {
        guard let bytes else { return "–" }
        let kb = bytes / 1000
        if kb < 999.5 { return "\(Int(kb.rounded())) KB/s" }
        let mb = kb / 1000
        return mb < 99.95 ? String(format: "%.1f MB/s", mb) : "\(Int(mb.rounded())) MB/s"
    }
}
