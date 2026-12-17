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
    var gpu: Double = 0
}

struct Volume: Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let total: Double
    let free: Double
    var ejectable = false
    var used: Double { max(0, total - free) }
    var fraction: Double { total > 0 ? used / total : 0 }
}

/// How hard macOS is working to find memory. A high percentage alone is normal on a Mac;
/// this is the level the system itself uses.
enum MemoryPressure: Int {
    case normal = 1, warning = 2, critical = 4
    static func read() -> MemoryPressure? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return MemoryPressure(rawValue: Int(level))
    }
    @MainActor func title(_ p: Preferences) -> String {
        switch self {
        case .normal: return p.t("Normal", "Normal")
        case .warning: return p.t("Elevada", "High")
        case .critical: return p.t("Crítica", "Critical")
        }
    }
}

struct Snapshot {
    var cpu: Double = 0
    var cores: [Double] = []
    var memoryUsed: Double = 0
    var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    var memoryWired: Double = 0
    var memoryCompressed: Double = 0
    var memoryFree: Double = 0
    var memoryCached: Double = 0
    var memoryApp: Double = 0
    var pressure: MemoryPressure?
    var diskRead: Double = 0
    var diskWrite: Double = 0
    var gpu: GPUInfo?
    var swapUsed: Double = 0
    var download: Double = 0
    var upload: Double = 0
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
    /// The startup disk, whatever order macOS lists the volumes in.
    var mainVolume: Volume? { volumes.first { $0.path == "/" } ?? volumes.first }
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
    /// Interface counters are 32 bits wide and restart from zero every 4 GB. A short step past the
    /// end is a wrap; anything larger is an interface that was reset.
    static func wrappingRate(previous: UInt64, current: UInt64, elapsed: Double) -> Double {
        guard current < previous, previous <= UInt64(UInt32.max), elapsed > 0 else { return rate(previous: previous, current: current, elapsed: elapsed) }
        let delta = current + (UInt64(UInt32.max) + 1) - previous
        return delta < 1 << 30 ? Double(delta) / elapsed : 0
    }
}

// Mutable sampling state is protected for callers on any queue.
final class MetricsReader: @unchecked Sendable {
    private let lock = NSLock()
    private var previousCPU: [UInt32] = []
    private var previousTraffic: [String: Traffic] = [:]
    private var previousTime: TimeInterval?
    private var previousDisk: Traffic?
    private var cachedVolumes: [Volume] = []
    private var diskTime: TimeInterval = 0
    let chip: String = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(1, size))
        if sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 { return String(cString: buffer) }
        return "Mac"
    }()

    func invalidateVolumes() { lock.lock(); diskTime = 0; cachedVolumes = []; lock.unlock() }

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
        if let vm = MemoryStats.read() {
            let page = Double(MemoryStats.pageSize)
            s.memoryWired = Double(vm.wire_count) * page
            s.memoryCompressed = Double(vm.compressor_page_count) * page
            // Match Activity Monitor's application + wired + compressed accounting.
            let appPages = max(0, Double(vm.internal_page_count) - Double(vm.purgeable_count))
            s.memoryUsed = min(s.memoryTotal, appPages * page + s.memoryWired + s.memoryCompressed)
            s.memoryApp = appPages * page
            s.memoryFree = Double(vm.free_count) * page
            s.memoryCached = Double(vm.external_page_count) * page
            s.memoryAvailable = true
        }
        s.pressure = MemoryPressure.read()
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
        // Only interfaces that have carried traffic; idle Thunderbolt/bridge ports are noise.
        s.interfaces = traffic.filter { $0.value.received + $0.value.sent > 0 }.keys.sorted()
        if let previousTime {
            let elapsed = now - previousTime
            for (name, value) in traffic {
                if let old = previousTraffic[name] {
                    s.download += CPUDelta.wrappingRate(previous: old.received, current: value.received, elapsed: elapsed)
                    s.upload += CPUDelta.wrappingRate(previous: old.sent, current: value.sent, elapsed: elapsed)
                }
            }
        }
        let disk = SystemInfo.diskBytes()
        if let previousTime, let old = previousDisk {
            s.diskRead = CPUDelta.rate(previous: old.received, current: disk.received, elapsed: now - previousTime)
            s.diskWrite = CPUDelta.rate(previous: old.sent, current: disk.sent, elapsed: now - previousTime)
        }
        previousDisk = disk
        previousTraffic = traffic
        previousTime = now
        if now - diskTime > 30 || cachedVolumes.isEmpty {
            let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeIsBrowsableKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? [URL(fileURLWithPath: "/")]
            cachedVolumes = urls.compactMap { url in
                guard let values = try? url.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity,
                      total > 0, let available = values.volumeAvailableCapacity, values.volumeIsBrowsable != false else { return nil }
                // Finder also counts space macOS can reclaim; external disks may report 0 for it.
                let free = min(Int64(total), max(Int64(available), values.volumeAvailableCapacityForImportantUsage ?? 0))
                let ejectable = url.path != "/" && (values.volumeIsEjectable == true || values.volumeIsRemovable == true || values.volumeIsInternal == false)
                return Volume(name: values.volumeName ?? url.lastPathComponent, path: url.path, total: Double(total), free: Double(free), ejectable: ejectable)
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
        s.gpu = SystemInfo.gpus().max { $0.utilization < $1.utilization }
        s.uptime = now
        s.thermal = ProcessInfo.processInfo.thermalState
        return s
    }
}

@MainActor final class Monitor: ObservableObject {
    static let shared = Monitor()
    @Published var snapshot = Snapshot()
    @Published var history: [Sample] = []
    /// `-initialSection apps` on launch opens that section (used for screenshots and checks).
    @Published var selected: Section = UserDefaults.standard.string(forKey: "initialSection").flatMap(Section.init(rawValue:)) ?? .overview
    @Published var paused = false
    @Published var apps: [AppUsage] = []
    @Published var background: [AppUsage] = []
    @Published var appHistory: [String: [AppSample]] = [:]
    @Published var batteryHealth: BatteryHealth?
    @Published var addresses = NetworkAddresses()
    @Published var publicIP: String?
    @Published var fetchingPublicIP = false
    @Published var publicIPFailed = false
    let reader = MetricsReader()
    let processes = ProcessSampler()
    private var tick = 0

    func forceDiskRefresh() { reader.invalidateVolumes() }

    func fetchPublicIP() {
        guard !fetchingPublicIP else { return }
        fetchingPublicIP = true; publicIPFailed = false
        Task {
            publicIP = await SystemInfo.publicIP()
            publicIPFailed = publicIP == nil
            fetchingPublicIP = false
        }
    }
    private let queue = DispatchQueue(label: "dev.ividi.iSystemMonitor.metrics", qos: .utility)
    private var task: Task<Void, Never>?
    func start(preferences: Preferences) {
        guard task == nil else { return }
        _ = WebStatus.shared // listens before the server starts
        WebServer.shared.apply(preferences.webConfig)
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if preferences.keepHistory { await HistoryStore.shared.loadIfNeeded() }
                if !self.paused {
                    let reader = self.reader
                    let processes = self.processes
                    let slow = self.tick % 15 == 0
                    // All readings are taken off the main thread and published together, so the
                    // interface updates once per tick instead of once per value.
                    let (value, usage, battery, addresses) = await withCheckedContinuation { continuation in
                        self.queue.async {
                            let value = reader.read()
                            continuation.resume(returning: (value, processes.sample(), slow ? SystemInfo.battery() : nil, slow ? SystemInfo.addresses() : nil))
                        }
                    }
                    var history = self.history
                    if value.cpuAvailable {
                        let sample = Sample(date: Date(), cpu: value.cpu, memory: value.memoryFraction, download: value.download, upload: value.upload, gpu: value.gpu?.utilization ?? 0)
                        history.append(sample)
                        if preferences.keepHistory { HistoryStore.shared.record(sample, usage: usage.apps + usage.background) }
                        history.removeAll { $0.date < Date().addingTimeInterval(-300) }
                    }
                    self.snapshot = value
                    self.history = history
                    self.updateApps(usage.apps)
                    self.background = usage.background.sorted { $0.cpu > $1.cpu }
                    if slow { self.batteryHealth = battery; if let addresses, addresses != self.addresses { self.addresses = addresses } }
                    self.tick += 1
                    AlertEngine.shared.evaluate(value, usage: usage.apps + usage.background, preferences: preferences)
                }
                // Also while paused, so the web page always has the last reading.
                if preferences.webEnabled {
                    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
                    let metrics = (try? encoder.encode(WebMetrics(self.snapshot))) ?? Data("{}".utf8)
                    let apps = (try? encoder.encode(self.apps.prefix(20).map { ["name": $0.name, "id": $0.id, "cpu": String(format: "%.3f", $0.cpu), "memory": String(Int($0.memory))] })) ?? Data("[]".utf8)
                    WebServer.shared.update(metrics: metrics, apps: apps)
                }
                try? await Task.sleep(nanoseconds: UInt64(preferences.interval * 1_000_000_000))
            }
        }
    }

    private func updateApps(_ usage: [AppUsage]) {
        apps = usage.sorted { $0.cpu > $1.cpu }
        let now = Date()
        var history = appHistory
        for app in usage { history[app.id, default: []].append(AppSample(date: now, cpu: app.cpu, memory: app.memory)) }
        let alive = Set(usage.map(\.id))
        for key in history.keys {
            if !alive.contains(key) { history[key] = nil; continue }
            history[key]?.removeAll { $0.date < now.addingTimeInterval(-300) }
        }
        appHistory = history
    }
}
