import Foundation
import Darwin
import IOKit.ps

struct Traffic: Equatable {
    var received: UInt64 = 0
    var sent: UInt64 = 0
}

struct Sample: Identifiable {
    let id = UUID()
    let date: Date
    let cpu: Double
    let memory: Double
    let download: Double
    let upload: Double
}

struct Volume: Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let total: Double
    let free: Double
    var used: Double { max(0, total - free) }
    var fraction: Double { total > 0 ? used / total : 0 }
}

struct Snapshot {
    var cpu: Double = 0
    var cores: [Double] = []
    var memoryUsed: Double = 0
    var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    var memoryWired: Double = 0
    var memoryCompressed: Double = 0
    var swapUsed: Double = 0
    var download: Double = 0
    var upload: Double = 0
    var traffic = Traffic()
    var interfaces: [String] = []
    var volumes: [Volume] = []
    var battery: Double?
    var charging = false
    var onAC = true
    var batteryTime: Int?
    var thermal = ProcessInfo.ThermalState.nominal
    var uptime: TimeInterval = 0
    var cpuAvailable = false
    var memoryAvailable = false
    var networkAvailable = false
    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }
}

struct CPUDelta {
    static func usage(previous: [UInt32], current: [UInt32]) -> [Double] {
        guard previous.count == current.count, current.count % 4 == 0 else { return [] }
        return stride(from: 0, to: current.count, by: 4).map { offset in
            let delta = (0..<4).map { UInt64(current[offset + $0] &- previous[offset + $0]) }
            let total = delta.reduce(0, +)
            return total > 0 ? Double(total - delta[Int(CPU_STATE_IDLE)]) / Double(total) : 0
        }
    }
    static func rate(previous: UInt64, current: UInt64, elapsed: Double) -> Double {
        guard elapsed > 0, current >= previous else { return 0 }
        return Double(current - previous) / elapsed
    }
}

// Mutable sampling state is protected for callers on any queue.
final class MetricsReader: @unchecked Sendable {
    private let lock = NSLock()
    private var previousCPU: [UInt32] = []
    private var previousTraffic: [String: Traffic] = [:]
    private var previousTime: TimeInterval?
    private var cachedVolumes: [Volume] = []
    private var diskTime: TimeInterval = 0
    let chip: String = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(1, size))
        if sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 { return String(cString: buffer) }
        return "Mac"
    }()

    func read() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        var s = Snapshot()
        let now = ProcessInfo.processInfo.systemUptime
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        if host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &count) == KERN_SUCCESS, let info {
            let ticks = (0..<Int(count)).map { UInt32(bitPattern: info[$0]) }
            s.cores = CPUDelta.usage(previous: previousCPU, current: ticks)
            s.cpuAvailable = !s.cores.isEmpty
            if !s.cores.isEmpty { s.cpu = s.cores.reduce(0, +) / Double(s.cores.count) }
            previousCPU = ticks
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(count) * MemoryLayout<integer_t>.size))
        }
        var vm = vm_statistics64_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount) }
        }
        if result == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            s.memoryWired = Double(vm.wire_count) * page
            s.memoryCompressed = Double(vm.compressor_page_count) * page
            // Match Activity Monitor's application + wired + compressed accounting.
            let appPages = max(0, Double(vm.internal_page_count) - Double(vm.purgeable_count))
            s.memoryUsed = min(s.memoryTotal, appPages * page + s.memoryWired + s.memoryCompressed)
            s.memoryAvailable = true
        }
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 { s.swapUsed = Double(swap.xsu_used) }
        var address: UnsafeMutablePointer<ifaddrs>?
        var traffic: [String: Traffic] = [:]
        if getifaddrs(&address) == 0 {
            s.networkAvailable = true
            var cursor = address
            while let item = cursor {
                let a = item.pointee
                let name = String(cString: a.ifa_name)
                if a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), a.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                   a.ifa_flags & UInt32(IFF_UP) != 0, let data = a.ifa_data {
                    let counters = data.assumingMemoryBound(to: if_data.self).pointee
                    // Physical interfaces avoid counting traffic twice through VPN/bridge tunnels.
                    if name.hasPrefix("en") {
                        traffic[name] = Traffic(received: UInt64(counters.ifi_ibytes), sent: UInt64(counters.ifi_obytes))
                    }
                }
                cursor = a.ifa_next
            }
            freeifaddrs(address)
        }
        s.interfaces = traffic.keys.sorted()
        if let previousTime {
            let elapsed = now - previousTime
            for (name, value) in traffic {
                if let old = previousTraffic[name] {
                    s.download += CPUDelta.rate(previous: old.received, current: value.received, elapsed: elapsed)
                    s.upload += CPUDelta.rate(previous: old.sent, current: value.sent, elapsed: elapsed)
                }
            }
        }
        for value in traffic.values { s.traffic.received += value.received; s.traffic.sent += value.sent }
        previousTraffic = traffic
        previousTime = now
        if now - diskTime > 30 || cachedVolumes.isEmpty {
            let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsBrowsableKey]
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? [URL(fileURLWithPath: "/")]
            cachedVolumes = urls.compactMap { url in
                guard let values = try? url.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity,
                      total > 0, let free = values.volumeAvailableCapacity, values.volumeIsBrowsable != false else { return nil }
                return Volume(name: values.volumeName ?? url.lastPathComponent, path: url.path, total: Double(total), free: Double(free))
            }
            diskTime = now
        }
        s.volumes = cachedVolumes
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = d[kIOPSCurrentCapacityKey] as? Double,
                      let maxCapacity = d[kIOPSMaxCapacityKey] as? Double, maxCapacity > 0 else { continue }
                s.battery = min(1, max(0, current / maxCapacity))
                s.charging = d[kIOPSIsChargingKey] as? Bool ?? false
                s.onAC = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                let time = d[s.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
                s.batteryTime = time.flatMap { $0 > 0 ? $0 : nil }
                break
            }
        }
        s.uptime = now
        s.thermal = ProcessInfo.processInfo.thermalState
        return s
    }
}

@MainActor final class Monitor: ObservableObject {
    static let shared = Monitor()
    @Published var snapshot = Snapshot()
    @Published var history: [Sample] = []
    @Published var selected: Section = .overview
    @Published var paused = false
    let reader = MetricsReader()
    private let queue = DispatchQueue(label: "dev.ividi.iSystemMonitor.metrics", qos: .utility)
    private var task: Task<Void, Never>?
    func start(preferences: Preferences) {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.paused {
                    let reader = self.reader
                    let value = await withCheckedContinuation { continuation in
                        self.queue.async { continuation.resume(returning: reader.read()) }
                    }
                    self.snapshot = value
                    if value.cpuAvailable {
                        self.history.append(Sample(date: Date(), cpu: value.cpu, memory: value.memoryFraction, download: value.download, upload: value.upload))
                        self.history.removeAll { $0.date < Date().addingTimeInterval(-300) }
                    }
                }
                try? await Task.sleep(nanoseconds: UInt64(preferences.interval * 1_000_000_000))
            }
        }
    }
}
