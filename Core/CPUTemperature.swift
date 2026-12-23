import Foundation
import IOKit

/// The average temperature of the CPU cores, from the sensors of the Mac's system controller. Needs no permission.
/// Apple doesn't document these sensors: that "Tp" and "Te" are the CPU cores comes from their names and from trying it.
nonisolated final class CPUTemperature {
    /// nil when this Mac doesn't give a value.
    @MainActor static let shared = CPUTemperature()

    private let connection: io_connect_t
    private var sensors: [UInt32] = []

    private init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var opened: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &opened) == KERN_SUCCESS else { return nil }
        connection = opened
        sensors = findSensors()
        guard read() != nil else { return nil }
    }

    deinit { IOServiceClose(connection) }

    /// In °C.
    func read() -> Double? { Self.average(sensors.compactMap(value)) }

    /// Sensors of a sleeping core can give 0 or nonsense.
    static func average(_ values: [Double]) -> Double? {
        let real = values.filter { $0 > 10 && $0 < 130 }
        return real.isEmpty ? nil : real.reduce(0, +) / Double(real.count)
    }

    static func isCore(_ key: UInt32) -> Bool { key >> 16 == code("Tp") || key >> 16 == code("Te") }

    static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    /// Which sensors there are differs by chip, so all keys are looked at. Done once.
    private func findSensors() -> [UInt32] {
        guard let count = value(Self.code("#KEY"), size: 4)?.reduce(0, { $0 << 8 | UInt32($1) }) else { return [] }
        return (0..<min(count, 10_000)).compactMap { index in
            var message = Message()
            message.command = 8; message.index = index
            guard let key = call(message)?.key, Self.isCore(key) else { return nil }
            message = Message()
            message.key = key; message.command = 9
            guard let info = call(message), info.type == Self.code("flt "), info.size == 4 else { return nil }
            return key
        }
    }

    private func value(_ key: UInt32) -> Double? {
        value(key, size: 4).map { Double(Float(bitPattern: $0.reversed().reduce(0) { $0 << 8 | UInt32($1) })) }
    }

    private func value(_ key: UInt32, size: UInt32) -> [UInt8]? {
        var message = Message()
        message.key = key; message.size = size; message.command = 5
        return call(message).map { Array($0.bytes[48..<48 + Int(size)]) }
    }

    private func call(_ message: Message) -> Message? {
        var reply = Message(), length = reply.bytes.count
        guard IOConnectCallStructMethod(connection, 2, message.bytes, message.bytes.count, &reply.bytes, &length) == KERN_SUCCESS, reply.result == 0 else { return nil }
        return reply
    }

    /// The controller's 80 byte message, by position, because Swift doesn't promise the layout of a struct.
    private struct Message {
        var bytes = [UInt8](repeating: 0, count: 80)
        var key: UInt32 { get { self[0] } set { self[0] = newValue } }
        var size: UInt32 { get { self[28] } set { self[28] = newValue } }
        var type: UInt32 { self[32] }
        var result: UInt8 { bytes[40] }
        var command: UInt8 { get { bytes[42] } set { bytes[42] = newValue } }
        var index: UInt32 { get { self[44] } set { self[44] = newValue } }

        private subscript(offset: Int) -> UInt32 {
            get { bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) } }
            set { bytes.withUnsafeMutableBytes { $0.storeBytes(of: newValue, toByteOffset: offset, as: UInt32.self) } }
        }
    }
}

/// The chips that were seen to give a believable temperature. Add one only after trying it on that chip: a Pro or Max may have other sensors.
nonisolated enum TestedChip {
    static let tested: Set<String> = ["Apple M2", "Apple M3", "Apple M5 Pro"]
    static let isTested = current.map(tested.contains) ?? false

    static var current: String? {
        var length = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &length, nil, 0) == 0, length > 1 else { return nil }
        var name = [UInt8](repeating: 0, count: length)
        guard sysctlbyname("machdep.cpu.brand_string", &name, &length, nil, 0) == 0 else { return nil }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
