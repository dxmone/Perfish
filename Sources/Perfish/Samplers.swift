import Foundation
import Darwin
import IOKit
import SystemConfiguration

// MARK: - CPU

struct CPUSample {
    var user: Double = 0
    var system: Double = 0
    var perCore: [Double] = []
    var total: Double { min(1, user + system) }
}

final class CPUSampler {
    private struct Ticks { var user, system, idle, nice: UInt32 }
    private var previous: [Ticks] = []

    func sample() -> CPUSample? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                  &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var current: [Ticks] = []
        for i in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * i
            func t(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
            current.append(Ticks(user: t(CPU_STATE_USER), system: t(CPU_STATE_SYSTEM),
                                 idle: t(CPU_STATE_IDLE), nice: t(CPU_STATE_NICE)))
        }
        defer { previous = current }
        guard previous.count == current.count else { return nil }

        var sample = CPUSample()
        var totUser = 0.0, totSys = 0.0, totAll = 0.0
        for (old, new) in zip(previous, current) {
            let user = Double(new.user &- old.user) + Double(new.nice &- old.nice)
            let sys = Double(new.system &- old.system)
            let idle = Double(new.idle &- old.idle)
            let all = user + sys + idle
            sample.perCore.append(all > 0 ? (user + sys) / all : 0)
            totUser += user; totSys += sys; totAll += all
        }
        if totAll > 0 {
            sample.user = totUser / totAll
            sample.system = totSys / totAll
        }
        return sample
    }

    static func loadAverage() -> [Double] {
        var avg = [Double](repeating: 0, count: 3)
        return getloadavg(&avg, 3) == 3 ? avg : []
    }
}

// MARK: - Memory

struct MemorySample {
    var total: UInt64 = ProcessInfo.processInfo.physicalMemory
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: Int32 = 1 // 1 = normal, 2 = varning, 4 = kritisk
    var used: UInt64 { app + wired + compressed }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

enum MemorySampler {
    static func sample() -> MemorySample {
        var s = MemorySample()
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            var pageSize: vm_size_t = 0
            host_page_size(mach_host_self(), &pageSize)
            let ps = UInt64(pageSize)
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            s.app = (internalPages > purgeable ? internalPages - purgeable : 0) * ps
            s.wired = UInt64(stats.wire_count) * ps
            s.compressed = UInt64(stats.compressor_page_count) * ps
            s.cached = (UInt64(stats.external_page_count) + purgeable) * ps
        }

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            s.swapUsed = swap.xsu_used
        }
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            s.pressure = level
        }
        return s
    }
}

// MARK: - Network

struct NetworkCounters { var bytesIn: UInt64 = 0; var bytesOut: UInt64 = 0 }

enum NetworkSampler {
    /// Summerar trafik på fysiska gränssnitt (en*, pdp_ip*) med 64-bitarsräknare.
    static func counters() -> NetworkCounters {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return .init() }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return .init() }

        var result = NetworkCounters()
        buf.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &nameBuf) != nil {
                        let name = String(cString: nameBuf)
                        if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                            result.bytesIn &+= m.ifm_data.ifi_ibytes
                            result.bytesOut &+= m.ifm_data.ifi_obytes
                        }
                    }
                }
                offset += msgLen
            }
        }
        return result
    }

    /// Primärt gränssnitt och dess IPv4-adress.
    static func primaryInterface() -> (name: String, ip: String?)? {
        guard let dict = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let name = dict["PrimaryInterface"] as? String else { return nil }
        var ip: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let first = ifaddr {
            defer { freeifaddrs(ifaddr) }
            for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
                let ifa = ptr.pointee
                guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                      String(cString: ifa.ifa_name) == name else { continue }
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    ip = String(cString: host)
                    break
                }
            }
        }
        return (name, ip)
    }
}

// MARK: - Disk

struct DiskCounters { var read: UInt64 = 0; var written: UInt64 = 0 }

enum DiskSampler {
    static func counters() -> DiskCounters {
        var result = DiskCounters()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS else {
            return result
        }
        defer { IOObjectRelease(iter) }
        while case let service = IOIteratorNext(iter), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            result.read &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            result.written &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return result
    }

    static func space() -> (free: Int64, total: Int64)? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { return nil }
        return (free, Int64(total))
    }
}

// MARK: - GPU

struct GPUSample {
    var utilization: Double = 0
    var renderer: Double = 0
    var tiler: Double = 0
    var memoryInUse: UInt64 = 0
}

enum GPUSampler {
    static func sample() -> GPUSample {
        var result = GPUSample()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else {
            return result
        }
        defer { IOObjectRelease(iter) }
        while case let service = IOIteratorNext(iter), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            func pct(_ key: String) -> Double { ((stats[key] as? NSNumber)?.doubleValue ?? 0) / 100 }
            result.utilization = max(result.utilization, pct("Device Utilization %"))
            result.renderer = max(result.renderer, pct("Renderer Utilization %"))
            result.tiler = max(result.tiler, pct("Tiler Utilization %"))
            result.memoryInUse += (stats["In use system memory"] as? NSNumber)?.uint64Value ?? 0
        }
        return result
    }

    static func info() -> (model: String, cores: Int?)? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        let service = IOIteratorNext(iter)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let model = IORegistryEntryCreateCFProperty(service, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        let cores = (IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber)?.intValue
        return (model ?? "GPU", cores)
    }
}

// MARK: - Processer

struct ProcessEntry: Identifiable {
    let pid: Int32
    let name: String
    let cpu: Double     // procent av en kärna, kan bli > 100
    let memory: UInt64  // byte (RSS)
    var id: Int32 { pid }
}

enum ProcessSampler {
    /// /bin/ps är setuid och ser alla processer, även systemets.
    static func sample() -> [ProcessEntry] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var entries: [ProcessEntry] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]),
                  let cpu = Double(parts[1].replacingOccurrences(of: ",", with: ".")),
                  let rss = UInt64(parts[2]) else { continue }
            entries.append(ProcessEntry(pid: pid, name: String(parts[3]), cpu: cpu, memory: rss * 1024))
        }
        return entries
    }
}

// MARK: - System

enum SystemInfo {
    static func cpuBrand() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    static func coreCounts() -> (performance: Int, efficiency: Int)? {
        func read(_ name: String) -> Int? {
            var v: Int32 = 0
            var size = MemoryLayout<Int32>.size
            return sysctlbyname(name, &v, &size, nil, 0) == 0 ? Int(v) : nil
        }
        guard let p = read("hw.perflevel0.logicalcpu"), let e = read("hw.perflevel1.logicalcpu") else { return nil }
        return (p, e)
    }
}
