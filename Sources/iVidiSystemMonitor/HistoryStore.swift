import Foundation
import os

private let historyLog = Logger(subsystem: "dev.ividi.iSystemMonitor", category: "history")

/// One minute of averages. Short keys keep the file small (about 1 MB for seven days).
struct HistoryPoint: Codable, Equatable {
    var t: Int                   // start of the minute, seconds since 1970
    var cpu: Double
    var mem: Double
    var gpu: Double
    var down: Double
    var up: Double
    var app: String?             // busiest app or process in that minute
    var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }
}

/// Averages live samples into one point per minute.
struct MinuteAccumulator {
    private var minute: Int?
    private var count = 0.0
    private var cpu = 0.0, mem = 0.0, gpu = 0.0, down = 0.0, up = 0.0
    private var apps: [String: Double] = [:]

    /// Adds a sample and returns the previous minute once it is complete.
    mutating func add(_ s: Sample, usage: [AppUsage]) -> HistoryPoint? {
        let now = Int(s.date.timeIntervalSince1970) / 60 * 60
        var finished: HistoryPoint?
        if let minute, minute != now { finished = point(minute); self = MinuteAccumulator() }
        minute = now
        count += 1
        cpu += s.cpu; mem += s.memory; gpu += s.gpu; down += s.download; up += s.upload
        for app in usage where app.cpu > 0 { apps[app.name, default: 0] += app.cpu }
        return finished
    }

    private func point(_ minute: Int) -> HistoryPoint {
        func avg(_ v: Double) -> Double { (v / count * 1000).rounded() / 1000 }
        let top = apps.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        return HistoryPoint(t: minute, cpu: avg(cpu), mem: avg(mem), gpu: avg(gpu), down: (down / count).rounded(), up: (up / count).rounded(), app: top)
    }
}

enum HistoryRange: String, CaseIterable, Identifiable {
    case hour, day, week
    var id: String { rawValue }
    var seconds: Int { switch self { case .hour: return 3600; case .day: return 86_400; case .week: return 604_800 } }
    /// Width of each point on the chart, so a week draws as quickly as an hour.
    var bucket: Int { switch self { case .hour: return 60; case .day: return 300; case .week: return 1800 } }
    /// Axis marks on round local times, leaving out those too close to the right edge for their label.
    func marks(from start: Date, to end: Date, calendar: Calendar = .current) -> [Date] {
        let (unit, step): (Calendar.Component, Int)
        switch self { case .hour: (unit, step) = (.minute, 15); case .day: (unit, step) = (.hour, 4); case .week: (unit, step) = (.day, 1) }
        var mark = calendar.dateInterval(of: self == .hour ? .hour : .day, for: start)?.start ?? start
        var result: [Date] = []
        let last = end.addingTimeInterval(-Double(seconds) * 0.07)
        while mark <= last {
            if mark >= start { result.append(mark) }
            guard let next = calendar.date(byAdding: unit, value: step, to: mark), next > mark else { break }
            mark = next
        }
        return result
    }
    @MainActor func title(_ p: Preferences) -> String {
        switch self {
        case .hour: return p.t("1 hora", "1 hour")
        case .day: return p.t("24 horas", "24 hours")
        case .week: return p.t("7 dias", "7 days")
        }
    }
}

struct HistoryBucket: Identifiable, Equatable {
    var id: Int { t }
    var t: Int
    var cpu: Double
    var cpuPeak: Double
    var mem: Double
    var down: Double
    var up: Double
    var app: String?             // busiest app at the peak
    var segment: Int             // changes after a gap, so the line breaks while the Mac was off
    var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }
}

struct BusyApp: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var minutes: Int
}

enum HistoryMath {
    static func buckets(_ points: [HistoryPoint], width: Int) -> [HistoryBucket] {
        var result: [HistoryBucket] = []
        var group: [HistoryPoint] = []
        var segment = 0
        func flush() {
            guard let first = group.first, let peak = group.max(by: { $0.cpu < $1.cpu }) else { return }
            let n = Double(group.count)
            func avg(_ key: KeyPath<HistoryPoint, Double>) -> Double { group.reduce(0) { $0 + $1[keyPath: key] } / n }
            let t = first.t / width * width
            if let last = result.last, t - last.t > max(width, 120) { segment += 1 }
            result.append(HistoryBucket(t: t, cpu: avg(\.cpu), cpuPeak: peak.cpu, mem: avg(\.mem), down: avg(\.down), up: avg(\.up), app: peak.app, segment: segment))
            group = []
        }
        for p in points {
            if let first = group.first, first.t / width != p.t / width { flush() }
            group.append(p)
        }
        flush()
        return result
    }

    /// Apps that led the CPU during busy minutes, the longest first.
    static func busiest(_ points: [HistoryPoint], threshold: Double = 0.5, limit: Int = 5) -> [BusyApp] {
        var minutes: [String: Int] = [:]
        for p in points where p.cpu >= threshold { if let app = p.app { minutes[app, default: 0] += 1 } }
        return Array(minutes.map { BusyApp(name: $0.key, minutes: $0.value) }
            .sorted { ($1.minutes, $0.name) < ($0.minutes, $1.name) }.prefix(limit))
    }
}

/// Seven days of minute averages in a file that never leaves this Mac.
/// Each minute appends one line; the file is rewritten only to drop old lines.
@MainActor final class HistoryStore: ObservableObject {
    static let shared = HistoryStore(file: HistoryStore.defaultFile)
    nonisolated static let keep = 7 * 86_400

    @Published private(set) var points: [HistoryPoint] = []
    private let file: URL
    private let queue = DispatchQueue(label: "dev.ividi.iSystemMonitor.history", qos: .utility)
    private var accumulator = MinuteAccumulator()
    private var generation = 0
    private var dropped = 0
    private var loaded = false

    nonisolated static var defaultFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "iVidiSystemMonitor").appendingPathComponent("history.jsonl")
    }

    init(file: URL) { self.file = file }

    func loadIfNeeded() async { if !loaded { loaded = true; await load() } }

    func load(now: Date = Date()) async {
        let file = self.file, started = generation
        let oldest = Int(now.timeIntervalSince1970) - Self.keep
        let saved: [HistoryPoint] = await withCheckedContinuation { c in queue.async { c.resume(returning: Self.read(file, oldest: oldest)) } }
        // The history may have been deleted while the file was being read.
        guard started == generation else { return }
        points = saved.filter { old in points.first.map { old.t < $0.t } ?? true } + points
    }

    func record(_ sample: Sample, usage: [AppUsage]) {
        guard let point = accumulator.add(sample, usage: usage) else { return }
        // Skip a repeated or earlier minute, for example after the clock was changed.
        if let last = points.last, point.t <= last.t {
            guard last.t - point.t > 3600 else { return }
            points.removeAll { $0.t >= point.t }
        }
        points.append(point)
        let oldest = point.t - Self.keep
        let before = points.count
        if let first = points.first, first.t < oldest { points.removeAll { $0.t < oldest } }
        dropped += before - points.count
        let file = self.file
        if dropped >= 1440 {
            dropped = 0
            let all = points
            queue.async { Self.rewrite(file, all) }
        } else {
            queue.async { Self.append(file, point) }
        }
    }

    func clear() {
        generation += 1
        points = []; accumulator = MinuteAccumulator(); dropped = 0
        let file = self.file
        queue.async { try? FileManager.default.removeItem(at: file) }
    }

    /// Waits for pending writes; used when the app quits.
    func flush() { queue.sync {} }

    nonisolated static func read(_ file: URL, oldest: Int) -> [HistoryPoint] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        let lines = data.split(separator: UInt8(ascii: "\n"))
        // A damaged line (for example after a power cut) is skipped, not fatal.
        var points = lines.compactMap { try? decoder.decode(HistoryPoint.self, from: Data($0)) }.filter { $0.t >= oldest }
        points.sort { $0.t < $1.t }
        points = points.reduce(into: []) { if $0.last?.t == $1.t { $0[$0.count - 1] = $1 } else { $0.append($1) } }
        if points.count < lines.count { rewrite(file, points) }
        return points
    }

    nonisolated private static func line(_ point: HistoryPoint) -> Data {
        ((try? JSONEncoder().encode(point)) ?? Data()) + Data("\n".utf8)
    }

    nonisolated private static func append(_ file: URL, _ point: HistoryPoint) {
        guard let handle = try? FileHandle(forWritingTo: file) else { rewrite(file, [point]); return }
        defer { try? handle.close() }
        do { try handle.seekToEnd(); try handle.write(contentsOf: line(point)) }
        catch { historyLog.error("could not save history: \(error.localizedDescription, privacy: .public)") }
    }

    nonisolated private static func rewrite(_ file: URL, _ points: [HistoryPoint]) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try points.reduce(into: Data()) { $0.append(line($1)) }.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { historyLog.error("could not save history: \(error.localizedDescription, privacy: .public)") }
    }
}
