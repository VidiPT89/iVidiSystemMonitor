import AppKit
import Darwin

/// Memory used by one app, including the helper processes inside its bundle.
struct AppMemory: Identifiable, Hashable {
    let id: pid_t
    let name: String
    let bundleID: String?
    let bytes: Double
    let isFrontmost: Bool
}

/// Thorough cleanup in visible steps: flush pending writes, drop the file cache,
/// then show which apps hold the most memory so the user can choose what to quit.
@MainActor final class DeepCleaner: ObservableObject {
    static let shared = DeepCleaner()

    enum Step: Int, CaseIterable, Identifiable {
        case flush, purge, analyse
        var id: Int { rawValue }
    }
    enum State: Equatable { case pending, running, done, failed }

    @Published private(set) var running = false
    @Published private(set) var visible = false
    @Published private(set) var states: [Step: State] = [:]
    @Published private(set) var apps: [AppMemory] = []
    @Published var selection: Set<pid_t> = []
    @Published private(set) var cacheFreed: Double = 0
    @Published private(set) var appsFreed: Double?
    @Published private(set) var quitting = false

    func start() {
        let cleaner = MemoryCleaner.shared
        guard !running, !cleaner.running else { return }
        running = true; visible = true
        apps = []; selection = []; cacheFreed = 0; appsFreed = nil
        states = Dictionary(uniqueKeysWithValues: Step.allCases.map { ($0, .pending) })
        let quiet = cleaner.passwordless
        let remember = cleaner.shouldRemember
        if remember { cleaner.beginRemembering() }
        Task {
            let before = MemoryStats.reclaimableBytes()

            set(.flush, .running)
            // Writing dirty pages to disk first lets purge release more of the cache.
            let flushed = await Self.background { MemoryCleaner.run("/bin/sync", []) }
            await pace()
            set(.flush, flushed ? .done : .failed)

            set(.purge, .running)
            let outcome = await Self.background { MemoryCleaner.performPurge(quiet: quiet, remember: remember) }
            cleaner.purgeFinished(remembered: remember, outcome: outcome)
            cacheFreed = MemoryStats.freed(before: before, after: MemoryStats.reclaimableBytes())
            await pace()
            if case .success = outcome { set(.purge, .done) } else { set(.purge, .failed) }

            set(.analyse, .running)
            let found = await Self.background { Self.appFootprints() }
            await pace()
            apps = Array(found.prefix(8))
            set(.analyse, .done)
            running = false
        }
    }

    /// Asks the selected apps to quit normally, so they can offer to save open work.
    func quitSelected() {
        let chosen = apps.filter { selection.contains($0.id) }
        guard !chosen.isEmpty, !quitting else { return }
        quitting = true
        let before = MemoryStats.reclaimableBytes()
        for app in chosen { NSRunningApplication(processIdentifier: app.id)?.terminate() }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            appsFreed = (appsFreed ?? 0) + MemoryStats.freed(before: before, after: MemoryStats.reclaimableBytes())
            let found = await Self.background { Self.appFootprints() }
            apps = Array(found.prefix(8))
            selection = []
            quitting = false
        }
    }

    func dismiss() { guard !running else { return }; visible = false }

    private func set(_ step: Step, _ state: State) { states[step] = state }

    /// Keeps each step on screen long enough to read; the work itself is real.
    private func pace() async { try? await Task.sleep(nanoseconds: 450_000_000) }

    nonisolated private static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }

    /// Regular apps sorted by memory footprint, helpers inside each bundle included.
    nonisolated static func appFootprints() -> [AppMemory] {
        let me = getpid()
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && $0.bundleIdentifier != "com.apple.finder" && $0.bundleURL != nil
        }
        let bundles = running.map { ($0, $0.bundleURL!.path + "/") }
        var totals: [pid_t: Double] = [:]
        for pid in allPIDs() {
            guard let path = executablePath(pid), let owner = owner(of: path, in: bundles.map { ($0.0.processIdentifier, $0.1) }) else { continue }
            totals[owner, default: 0] += footprint(pid)
        }
        return running.compactMap { app in
            guard let bytes = totals[app.processIdentifier], bytes > 0 else { return nil }
            return AppMemory(id: app.processIdentifier, name: app.localizedName ?? app.bundleIdentifier ?? "?", bundleID: app.bundleIdentifier, bytes: bytes, isFrontmost: app.isActive)
        }.sorted { $0.bytes > $1.bytes }
    }

    /// The app whose bundle contains this executable; the longest bundle path wins for nested apps.
    nonisolated static func owner(of path: String, in bundles: [(pid_t, String)]) -> pid_t? {
        bundles.filter { path.hasPrefix($0.1) }.max { $0.1.count < $1.1.count }?.0
    }

    nonisolated private static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) * 2)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(Int(max(0, count))))
    }

    nonisolated private static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    nonisolated private static func footprint(_ pid: pid_t) -> Double {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return result == 0 ? Double(info.ri_phys_footprint) : 0
    }
}
