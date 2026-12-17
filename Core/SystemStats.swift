import Foundation
import IOKit

/// Plain readings that need no permission. Each returns nil when macOS doesn't give a value.
nonisolated enum SystemStats {
    struct CPUTicks: Equatable { var busy: UInt64; var total: UInt64 }

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks, idle = UInt64(t.2), busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        return CPUTicks(busy: busy, total: busy + idle)
    }

    /// Share of time busy between two readings, 0...1. The kernel's counters are 32 bit and wrap.
    static func cpuUsage(from a: CPUTicks, to b: CPUTicks) -> Double? {
        guard b.total > a.total, b.busy >= a.busy else { return nil }
        return min(1, Double(b.busy - a.busy) / Double(b.total - a.total))
    }

    static func gpuUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any],
                  let percent = stats["Device Utilization %"] as? NSNumber else { continue }
            best = max(best ?? 0, min(1, percent.doubleValue / 100))
        }
        return best
    }

    /// How short of memory the Mac is, 0...1: the opposite of what `memory_pressure` calls the free percentage.
    /// Unlike memory used, it stays low while macOS is only filling spare memory.
    static func memoryPressure() -> Double? {
        var free: Int32 = 0, size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &free, &size, nil, 0) == 0, (0...100).contains(free) else { return nil }
        return Double(100 - free) / 100
    }

    struct Memory: Equatable {
        var app: Double, wired: Double, compressed: Double, total: Double
        /// The same sum Activity Monitor calls "memory used".
        var used: Double { app + wired + compressed }
    }

    static func memoryUsage() -> Double? { memory().map { min(1, max(0, $0.used / $0.total)) } }

    static func swapUsed() -> Double? {
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 ? Double(swap.xsu_used) : nil
    }

    /// In bytes.
    static func memory() -> Memory? {
        var v = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &v) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return nil }
        let page = Double(getpagesize())
        return Memory(app: max(0, Double(v.internal_page_count) - Double(v.purgeable_count)) * page, wired: Double(v.wire_count) * page,
                      compressed: Double(v.compressor_page_count) * page, total: Double(ProcessInfo.processInfo.physicalMemory))
    }

    struct Traffic: Equatable { var received: UInt64 = 0; var sent: UInt64 = 0 }

    /// Bytes through the physical interfaces (en…) since start-up. Tunnels are left out: their traffic passes through these too.
    static func interfaceTraffic() -> Traffic? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        length += 4096
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var total = Traffic()
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if isPhysical(m, in: raw, at: offset) {
                        total.received += m.ifm_data.ifi_ibytes
                        total.sent += m.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return total
    }

    /// The name follows the header, as the first address of the message.
    private static func isPhysical(_ m: if_msghdr2, in raw: UnsafeRawBufferPointer, at offset: Int) -> Bool {
        let start = offset + MemoryLayout<if_msghdr2>.size, name = 8 // sockaddr_dl.sdl_data
        guard m.ifm_addrs & RTA_IFP != 0, start + name + 2 <= raw.count, raw[start + 1] == UInt8(AF_LINK), raw[start + 5] >= 3 else { return false }
        return raw[start + name] == UInt8(ascii: "e") && raw[start + name + 1] == UInt8(ascii: "n")
    }

    /// On some Macs the interfaces count what is sent but never what arrives.
    static func receiveCounterLooksDead(_ t: Traffic) -> Bool { t.sent > 1_000_000 && t.received < t.sent / 1000 }
}
