import Darwin
import DeskCore
import Foundation
import IOKit.ps

/// Thin wrappers over the kernel / IOKit calls behind the system monitor. Each returns a
/// plain value snapshot, or nil when the call fails. They are synchronous and cheap but
/// are only called from `SystemMetricsSampler` off the main actor.
enum SystemMetricsCollectors {
    /// One send right to the host port, held for the process lifetime. Calling
    /// `mach_host_self()` per sample would add a user reference each time.
    private static let host: mach_port_t = mach_host_self()

    // MARK: - CPU

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // cpu_ticks is indexed by CPU_STATE_USER / SYSTEM / IDLE / NICE (0...3).
        let ticks = info.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    // MARK: - Memory

    static func memory() -> MemoryBreakdown? {
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = VMPageCounts(
            free: UInt64(stats.free_count), active: UInt64(stats.active_count),
            inactive: UInt64(stats.inactive_count), speculative: UInt64(stats.speculative_count),
            wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
            purgeable: UInt64(stats.purgeable_count), external: UInt64(stats.external_page_count),
            internal: UInt64(stats.internal_page_count))
        return MemoryBreakdown(pages: pages, pageSize: UInt64(pageSize),
                               physicalMemory: ProcessInfo.processInfo.physicalMemory)
    }

    // MARK: - Storage

    /// The volume holding the home directory.
    ///
    /// Available space is `volumeAvailableCapacityForImportantUsage`, not raw free space:
    /// APFS keeps purgeable data (iCloud-evictable files, caches, local snapshots) that the
    /// system frees on demand. "Important usage" counts that space as available — it is the
    /// figure Finder's "Available" shows — while raw free space (`df`) under-reports it.
    static func storage() -> StorageUsage? {
        let url = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                             .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity, total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage, available >= 0
        else { return nil }
        return StorageUsage(total: UInt64(total), available: UInt64(available))
    }

    // MARK: - Battery

    /// The internal battery, `.noBattery` if the Mac has none, nil if IOKit gave no answer.
    static func battery() -> BatteryReading? {
        // Copy rule: both objects are returned +1; takeRetainedValue hands them to ARC.
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            // Get rule: the description is owned by `blob`; do not release it.
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue()
                    as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  description[kIOPSIsPresentKey] as? Bool ?? true
            else { continue }
            let status = BatteryStatus(
                currentCapacity: description[kIOPSCurrentCapacityKey] as? Int,
                maxCapacity: description[kIOPSMaxCapacityKey] as? Int,
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                isCharged: description[kIOPSIsChargedKey] as? Bool ?? false,
                onExternalPower: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
            return status.map(BatteryReading.battery)
        }
        return .noBattery
    }

    // MARK: - Network

    /// Byte counters of every up, non-loopback interface. Prefers the 64-bit fields from
    /// `sysctl(NET_RT_IFLIST2)`; falls back to `getifaddrs`, whose `if_data` counters are 32-bit.
    ///
    /// Measured on macOS 26 (unprivileged): both sources return the same byte values, wrapped
    /// to 32 bits and rounded down to a multiple of 1024 (packet counts are exact). `netstat -ib`
    /// shows full 64-bit values, so this is a kernel restriction on ordinary processes. Deltas
    /// therefore always use wrap-aware arithmetic (`NetworkThroughput`), and rates have
    /// ±1 KB granularity per sample. Tunnel interfaces (utun*) carry traffic that is also
    /// counted on the physical interface, so VPN traffic is counted twice.
    static func networkCounters() -> NetworkCounters? {
        interfaceList2() ?? interfaceAddresses()
    }

    private static func interfaceList2() -> NetworkCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        // Interfaces can be added between the size query and the read; leave headroom.
        length += length / 8
        var buffer = [UInt8](repeating: 0, count: length)
        let ok = buffer.withUnsafeMutableBytes { sysctl(&mib, u_int(mib.count), $0.baseAddress, &length, nil, 0) }
        guard ok == 0 else { return nil }

        var interfaces: [String: InterfaceCounters] = [:]
        buffer.withUnsafeBytes { raw in
            let headerSize = MemoryLayout<if_msghdr>.size
            var offset = 0
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0, offset + messageLength <= length else { break }
                defer { offset += messageLength }
                guard Int32(header.ifm_type) == RTM_IFINFO2,
                      messageLength >= MemoryLayout<if_msghdr2>.size else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let flags = message.ifm_flags
                guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                      let name = interfaceName(index: message.ifm_index) else { continue }
                interfaces[name] = InterfaceCounters(received: message.ifm_data.ifi_ibytes,
                                                     sent: message.ifm_data.ifi_obytes)
            }
        }
        return NetworkCounters(interfaces: interfaces, width: .bits64)
    }

    private static func interfaceName(index: UInt16) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
        return buffer.withUnsafeMutableBufferPointer { storage -> String? in
            guard let base = storage.baseAddress, let name = if_indextoname(UInt32(index), base) else { return nil }
            return String(cString: name)
        }
    }

    private static func interfaceAddresses() -> NetworkCounters? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var interfaces: [String: InterfaceCounters] = [:]
        var cursor = first
        while let entry = cursor?.pointee {
            defer { cursor = entry.ifa_next }
            let flags = Int32(entry.ifa_flags)
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee
            else { continue }
            interfaces[String(cString: entry.ifa_name)] = InterfaceCounters(
                received: UInt64(data.ifi_ibytes), sent: UInt64(data.ifi_obytes))
        }
        return NetworkCounters(interfaces: interfaces, width: .bits32)
    }

    // MARK: - Uptime

    /// Boot time from `kern.boottime`, as seconds since 1970. Uptime derived from it is
    /// wall-clock time since boot, including time asleep (unlike `ProcessInfo.systemUptime`).
    static func bootTime() -> Double? {
        var value = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &value, &size, nil, 0) == 0, value.tv_sec > 0 else { return nil }
        return Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000
    }
}
