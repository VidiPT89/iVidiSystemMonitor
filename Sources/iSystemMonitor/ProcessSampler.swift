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

    func sample(cores: Int) -> [AppUsage] {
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
        for pid in Self.allPIDs() {
            guard let path = Self.executablePath(pid), let owner = DeepCleaner.owner(of: path, in: bundles) else { continue }
            var info = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            } == 0
            guard ok else { continue }
            let time = info.ri_user_time + info.ri_system_time
            current[pid] = time
            memory[owner, default: 0] += Double(info.ri_phys_footprint)
            if wall > 0, let old = previous[pid], time >= old {
                cpu[owner, default: 0] += Double(Self.toNanos(time - old, timebase)) / wall
            }
        }
        previous = current
        previousTime = now
        return apps.compactMap { app in
            guard let bytes = memory[app.pid] else { return nil }
            return AppUsage(id: app.id, pid: app.pid, name: app.name, cpu: cpu[app.pid] ?? 0, memory: bytes)
        }
    }

    /// rusage CPU times are in Mach absolute time units, which are not nanoseconds on Apple silicon.
    static func toNanos(_ ticks: UInt64, _ timebase: (numer: UInt64, denom: UInt64)) -> UInt64 {
        ticks.multipliedReportingOverflow(by: timebase.numer).overflow
            ? ticks / timebase.denom * timebase.numer
            : ticks * timebase.numer / timebase.denom
    }

    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) * 2)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(Int(max(0, count))))
    }

    static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}
