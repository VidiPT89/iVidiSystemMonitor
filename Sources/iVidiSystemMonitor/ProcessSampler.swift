import AppKit
import Darwin

/// Live CPU and memory for one app, helper processes included.
struct AppUsage: Identifiable, Hashable {
    var id: String               // bundle identifier, or name when missing
    var pid: pid_t
    var name: String
    var cpu: Double              // share of one core summed over processes (1 = 100% of one core)
    var memory: Double           // bytes
}

struct ProcessReport {
    var apps: [AppUsage] = []
    /// The user's processes outside open apps. macOS does not let an app read system-owned ones.
    var background: [AppUsage] = []
}

struct AppSample: Hashable {
    let date: Date
    let cpu: Double
    let memory: Double
}

/// Samples per-app CPU from CPU-time deltas, and memory from the physical footprint.
final class ProcessSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var previous: [pid_t: UInt64] = [:]
    private var previousTime: UInt64 = 0
    private let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(1, info.denom)))
    }()

    func sample() -> ProcessReport {
        lock.lock(); defer { lock.unlock() }
        let list = {
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.bundleURL != nil }
                .map { (pid: $0.processIdentifier, id: $0.bundleIdentifier ?? ($0.localizedName ?? "?"), name: $0.localizedName ?? $0.bundleIdentifier ?? "?", path: $0.bundleURL!.path + "/") }
        }
        let apps = Thread.isMainThread ? list() : DispatchQueue.main.sync(execute: list)
        let bundles = apps.map { ($0.pid, $0.path) }
        let now = mach_absolute_time()
        let wall = previousTime > 0 ? Double(Self.toNanos(now - previousTime, timebase)) : 0
        var current: [pid_t: UInt64] = [:]
        var cpu: [pid_t: Double] = [:]
        var memory: [pid_t: Double] = [:]
        var others: [String: AppUsage] = [:]
        for pid in Self.allPIDs() {
            guard let usage = Self.usage(pid), let path = Self.executablePath(pid) else { continue }
            let time = usage.time
            current[pid] = time
            var share = 0.0
            if wall > 0, let old = previous[pid], time >= old { share = Double(Self.toNanos(time - old, timebase)) / wall }
            if let owner = DeepCleaner.owner(of: path, in: bundles) {
                memory[owner, default: 0] += usage.memory
                cpu[owner, default: 0] += share
            } else {
                let name = Self.backgroundName(path)
                var entry = others[name] ?? AppUsage(id: "process:" + name, pid: pid, name: name, cpu: 0, memory: 0)
                entry.cpu += share
                entry.memory += usage.memory
                others[name] = entry
            }
        }
        previous = current
        previousTime = now
        let open = apps.compactMap { app -> AppUsage? in
            guard let bytes = memory[app.pid] else { return nil }
            return AppUsage(id: app.id, pid: app.pid, name: app.name, cpu: cpu[app.pid] ?? 0, memory: bytes)
        }
        return ProcessReport(apps: Self.uniqueIDs(open), background: Array(others.values))
    }

    /// Two open apps can share a bundle identifier (Xcode and its beta); lists need different ones.
    static func uniqueIDs(_ apps: [AppUsage]) -> [AppUsage] {
        var seen = Set<String>()
        return apps.map { app in
            var app = app
            if !seen.insert(app.id).inserted { app.id += "#\(app.pid)" }
            return app
        }
    }

    /// The app's name when the process lives in a bundle (menu bar apps), otherwise the executable's.
    static func backgroundName(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        if let bundle = parts.first(where: { $0.hasSuffix(".app") }) { return String(bundle.dropLast(4)) }
        return parts.last ?? path
    }

    /// rusage CPU times are in Mach absolute time units, which are not nanoseconds on Apple silicon.
    static func toNanos(_ ticks: UInt64, _ timebase: (numer: UInt64, denom: UInt64)) -> UInt64 {
        ticks.multipliedReportingOverflow(by: timebase.numer).overflow
            ? ticks / timebase.denom * timebase.numer
            : ticks * timebase.numer / timebase.denom
    }

    /// CPU time (Mach units) and memory for a process. The physical footprint matches Activity
    /// Monitor; inside the App Sandbox proc_pid_rusage is blocked, so the task info's resident size is used.
    static func usage(_ pid: pid_t) -> (time: UInt64, memory: Double)? {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        } == 0
        if ok { return (info.ri_user_time + info.ri_system_time, Double(info.ri_phys_footprint)) }
        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, size) == size else { return nil }
        return (task.pti_total_user + task.pti_total_system, Double(task.pti_resident_size))
    }

    /// Every process ID. proc_listallpids is blocked in the App Sandbox; sysctl KERN_PROC is not.
    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        if estimate > 0 {
            var pids = [pid_t](repeating: 0, count: Int(estimate) * 2)
            let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
            if count > 0 { return Array(pids.prefix(Int(count))) }
        }
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size += size / 4
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }
        return procs.prefix(size / MemoryLayout<kinfo_proc>.stride).map { $0.kp_proc.p_pid }.filter { $0 > 0 }
    }

    static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}
