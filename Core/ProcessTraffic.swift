import Foundation

/// Adds up what each connection has received, without counting anything from before the start.
nonisolated struct ReceivedTally<ID: Hashable> {
    private var last: [ID: UInt64] = [:]
    private(set) var total: UInt64 = 0
    /// Until this is set, counts only mark where each connection stood.
    var isCounting = false
    var openCount: Int { last.count }

    mutating func update(_ id: ID, received: UInt64) {
        let before = last[id] ?? 0
        if isCounting, received > before { total += received - before }
        last[id] = max(before, received)
    }

    mutating func closed(_ id: ID) { last[id] = nil }
}

/// Received bytes for Macs whose interfaces don't count them, added up from the user's own connections.
///
/// Uses the private NetworkStatistics framework, as `nettop` does. Running `nettop` itself is not an option:
/// if Menu Hike died it would live on and use a whole CPU core. System-owned processes are not visible here,
/// so macOS updates don't show, and traffic passed on by security software isn't counted twice.
nonisolated final class ConnectionCounter: @unchecked Sendable {
    private typealias Object = UnsafeMutableRawPointer
    private typealias Found = @convention(block) (Object, Object?) -> Void
    private typealias Counts = @convention(block) (CFDictionary) -> Void
    private typealias Done = @convention(block) () -> Void
    private typealias Create = @convention(c) (CFAllocator?, DispatchQueue, @escaping Found) -> Object?
    private typealias Add = @convention(c) (Object, Int32, Int32) -> Int32
    private typealias Query = @convention(c) (Object, @escaping Done) -> Void
    private typealias SetCounts = @convention(c) (Object, @escaping Counts) -> Void
    private typealias SetRemoved = @convention(c) (Object, @escaping Done) -> Void
    private typealias Destroy = @convention(c) (Object) -> Void

    /// Every interface type but loopback: unknown, cellular, Wi-Fi, wired, AWDL.
    private static let external: Int32 = 0x1 | 0x4 | 0x8 | 0x10 | 0x20

    private let queue = DispatchQueue(label: "jp.kaneru.menuhike.connections", qos: .utility)
    private let manager: Object, query: Query, destroy: Destroy
    private final class State: @unchecked Sendable { // used on `queue` only
        var tally = ReceivedTally<Int>(), next = 0
    }
    private let state = State()

    init?() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }
        guard let create = symbol("NStatManagerCreate", Create.self),
              let addTCP = symbol("NStatManagerAddAllTCPWithFilter", Add.self),
              let addUDP = symbol("NStatManagerAddAllUDPWithFilter", Add.self),
              let query = symbol("NStatManagerQueryAllSources", Query.self),
              let setCounts = symbol("NStatSourceSetCountsBlock", SetCounts.self),
              let setRemoved = symbol("NStatSourceSetRemovedBlock", SetRemoved.self),
              let destroy = symbol("NStatManagerDestroy", Destroy.self) else { return nil }
        let state = state
        guard let manager = create(nil, queue, { source, _ in
            state.next += 1
            let id = state.next
            setCounts(source) { counts in
                if let bytes = (counts as NSDictionary)["rxBytes"] as? NSNumber { state.tally.update(id, received: bytes.uint64Value) }
            }
            setRemoved(source) { state.tally.closed(id) }
        }) else { return nil }
        self.manager = manager; self.query = query; self.destroy = destroy
        _ = addTCP(manager, Self.external, 0)
        _ = addUDP(manager, Self.external, 0)
        query(manager) { state.tally.isCounting = true }
    }

    deinit { destroy(manager) }

    /// Asks for fresh counts; they show in `total` a moment later.
    func refresh() { query(manager) {} }

    var total: UInt64 { queue.sync { state.tally.total } }
    var openCount: Int { queue.sync { state.tally.openCount } }
}
