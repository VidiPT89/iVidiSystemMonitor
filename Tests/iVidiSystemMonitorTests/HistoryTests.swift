import XCTest
@testable import iVidiSystemMonitor

final class ReadingTests: XCTestCase {
    func testNetworkCounterWrapIsNotZero() {
        let top = UInt64(UInt32.max)
        XCTAssertEqual(CPUDelta.wrappingRate(previous: top - 99, current: 100, elapsed: 2), 100)
        XCTAssertEqual(CPUDelta.wrappingRate(previous: 5000, current: 100, elapsed: 2), 0, "a reset interface is not traffic")
        XCTAssertEqual(CPUDelta.wrappingRate(previous: 100, current: 500, elapsed: 2), 200)
    }
    func testDisksUseDecimalUnitsLikeFinder() {
        Display.locale = Locale(identifier: "en_US")
        XCTAssertEqual(Display.storage(994_610_155_520), "994.61 GB")
        XCTAssertEqual(Display.storage(1_000_000_000_000), "1 TB")
        XCTAssertEqual(Display.bytes(1_073_741_824), "1 GB")
        XCTAssertEqual(Display.minutes(45), "45 min")
        XCTAssertEqual(Display.minutes(312), "5h 12m")
        XCTAssertEqual(Display.minutes(60), "1h")
    }
    func testDiskFreeSpaceStaysWithinTheVolume() throws {
        let disk = try XCTUnwrap(MetricsReader().read().mainVolume)
        XCTAssertEqual(disk.path, "/")
        XCTAssertGreaterThan(disk.free, 0)
        XCTAssertLessThanOrEqual(disk.free, disk.total)
    }
    func testPressureAndDiskCountersAreReadable() {
        XCTAssertNotNil(MemoryPressure.read())
        let first = SystemInfo.diskBytes(), second = SystemInfo.diskBytes()
        XCTAssertGreaterThanOrEqual(second.received, first.received)
        XCTAssertGreaterThanOrEqual(second.sent, first.sent)
    }
    func testBackgroundNames() {
        XCTAssertEqual(ProcessSampler.backgroundName("/Applications/Tool.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"), "Tool")
        XCTAssertEqual(ProcessSampler.backgroundName("/opt/homebrew/bin/node"), "node")
    }
}

final class AlertRuleTests: XCTestCase {
    func testFullDiskOnlyRepeatsWhenWorse() {
        XCTAssertTrue(AlertEngine.gotWorse(level: 0.91, last: nil, step: 0.02))
        XCTAssertFalse(AlertEngine.gotWorse(level: 0.91, last: 0.91, step: 0.02))
        XCTAssertFalse(AlertEngine.gotWorse(level: 0.92, last: 0.91, step: 0.02))
        XCTAssertTrue(AlertEngine.gotWorse(level: 0.93, last: 0.91, step: 0.02))
    }
    func testMemoryFollowsThePressureLevel() {
        XCTAssertFalse(AlertEngine.memoryIsShort(pressure: .normal, fraction: 0.99, limit: 0.9))
        XCTAssertTrue(AlertEngine.memoryIsShort(pressure: .warning, fraction: 0.5, limit: 0.9))
        XCTAssertTrue(AlertEngine.memoryIsShort(pressure: nil, fraction: 0.95, limit: 0.9))
    }
    func testCulpritIsTheHeaviestAboveTheMinimum() {
        let usage = [AppUsage(id: "a", pid: 1, name: "A", cpu: 0.2, memory: 9), AppUsage(id: "b", pid: 2, name: "B", cpu: 3, memory: 1)]
        XCTAssertEqual(AlertEngine.culprit(usage, by: \.cpu, minimum: 0.3), "B")
        XCTAssertEqual(AlertEngine.culprit(usage, by: \.memory, minimum: 0), "A")
        XCTAssertNil(AlertEngine.culprit(usage, by: \.cpu, minimum: 4))
        XCTAssertNil(AlertEngine.culprit([], by: \.cpu, minimum: 0))
    }
}

@MainActor final class HistoryTests: XCTestCase {
    private let base = 1_800_000_000 / 1800 * 1800
    private var file: URL!
    override func setUp() async throws { file = FileManager.default.temporaryDirectory.appendingPathComponent("ividi-\(UUID().uuidString)/history.jsonl") }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    private func sample(_ t: Int, cpu: Double) -> Sample { Sample(date: Date(timeIntervalSince1970: TimeInterval(t)), cpu: cpu, memory: 0.5, download: 100, upload: 10, gpu: 0) }
    private func point(_ t: Int, cpu: Double, app: String? = "A") -> HistoryPoint { HistoryPoint(t: t, cpu: cpu, mem: 0.5, gpu: 0, down: 1, up: 1, app: app) }
    private func app(_ name: String, _ cpu: Double) -> AppUsage { AppUsage(id: name, pid: 1, name: name, cpu: cpu, memory: 1) }

    func testMinuteAverageNamesTheBusiestApp() {
        var acc = MinuteAccumulator()
        XCTAssertNil(acc.add(sample(base, cpu: 0.2), usage: [app("A", 1), app("B", 0.5)]))
        XCTAssertNil(acc.add(sample(base + 30, cpu: 0.4), usage: [app("B", 2)]))
        let done = acc.add(sample(base + 61, cpu: 1), usage: [])
        XCTAssertEqual(done, HistoryPoint(t: base, cpu: 0.3, mem: 0.5, gpu: 0, down: 100, up: 10, app: "B"))
    }

    func testBucketsKeepPeaksAndBreakAtGaps() {
        let b = HistoryMath.buckets([point(base, cpu: 0.1), point(base + 60, cpu: 0.9, app: "X"), point(base + 300, cpu: 0.2), point(base + 9000, cpu: 0.3)], width: 300)
        XCTAssertEqual(b.map(\.t), [base, base + 300, base + 9000])
        XCTAssertEqual(b[0].cpu, 0.5, accuracy: 0.0001)
        XCTAssertEqual(b[0].cpuPeak, 0.9)
        XCTAssertEqual(b[0].app, "X")
        XCTAssertEqual(b.map(\.segment), [0, 0, 1])
        XCTAssertTrue(HistoryMath.buckets([], width: 60).isEmpty)
    }

    func testBusiestCountsOnlyBusyMinutes() {
        let list = HistoryMath.busiest([point(0, cpu: 0.9, app: "A"), point(60, cpu: 0.8, app: "B"), point(120, cpu: 0.7, app: "B"), point(180, cpu: 0.1, app: "C")])
        XCTAssertEqual(list, [BusyApp(name: "B", minutes: 2), BusyApp(name: "A", minutes: 1)])
    }

    func testHistorySurvivesRestartAndDamagedLines() async throws {
        let store = HistoryStore(file: file)
        for i in 0...3 { store.record(sample(base + i * 60, cpu: 0.5), usage: [app("A", 1)]) }
        store.flush()
        XCTAssertEqual(store.points.count, 3)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("{\"t\":12".utf8)); try handle.close()
        let again = HistoryStore(file: file)
        await again.load(now: Date(timeIntervalSince1970: TimeInterval(base + 300)))
        XCTAssertEqual(again.points, store.points)
        // The damaged line is gone, so the next minute is saved on a line of its own.
        for i in 5...6 { again.record(sample(base + i * 60, cpu: 0.5), usage: []) }
        again.flush()
        XCTAssertEqual(HistoryStore.read(file, oldest: 0).count, 4)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
    }

    func testOldHistoryIsDroppedAndClearDeletesTheFile() async throws {
        let store = HistoryStore(file: file)
        for i in 0...2 { store.record(sample(base + i * 60, cpu: 0.5), usage: []) }
        let later = base + HistoryStore.keep + 150
        store.record(sample(later, cpu: 0.5), usage: []); store.record(sample(later + 60, cpu: 0.5), usage: [])
        XCTAssertEqual(store.points.count, 2, "the two oldest minutes are past seven days")
        store.flush()
        store.clear(); store.flush()
        XCTAssertTrue(store.points.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testAxisMarksAreRoundTimesInsideTheRange() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        let end = Date(timeIntervalSince1970: TimeInterval(base + 1234))
        for range in HistoryRange.allCases {
            let start = end.addingTimeInterval(-Double(range.seconds))
            let marks = range.marks(from: start, to: end, calendar: calendar)
            XCTAssertTrue((3...7).contains(marks.count), "\(range): \(marks.count)")
            XCTAssertTrue(marks.allSatisfy { $0 >= start && $0 < end })
            XCTAssertTrue(marks.allSatisfy { calendar.component(.minute, from: $0) % 15 == 0 && calendar.component(.second, from: $0) == 0 })
        }
    }

    func testMinuteCSV() {
        let csv = CSVExporter.minutes([point(0, cpu: 0.5, app: "=X")])
        XCTAssertEqual(csv.split(separator: "\n").last, "1970-01-01T00:00:00Z,50.0,50.0,0.0,1,1,\"'=X\"")
    }
}

final class WebStatusTests: XCTestCase {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock(); private var value = WebServer.Status.off
        var status: WebServer.Status { get { lock.lock(); defer { lock.unlock() }; return value } set { lock.lock(); value = newValue; lock.unlock() } }
    }
    private func make() -> (WebServer, Box) { let s = WebServer(), b = Box(); s.onStatus = { b.status = $0 }; return (s, b) }
    private func wait(_ box: Box, _ wanted: WebServer.Status) {
        let end = Date().addingTimeInterval(4)
        while box.status != wanted, Date() < end { Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertEqual(box.status, wanted)
    }

    func testReportsRunningBusyInvalidAndOff() {
        let port = Int.random(in: 41000...48000)
        let (first, a) = make(), (second, b) = make()
        first.apply(.init(enabled: true, lan: false, port: port, key: "k", allowed: "")); wait(a, .running)
        second.apply(.init(enabled: true, lan: false, port: port, key: "k", allowed: "")); wait(b, .failed("busy"))
        second.apply(.init(enabled: true, lan: false, port: 80, key: "k", allowed: "")); wait(b, .failed("port"))
        second.apply(.init(enabled: true, lan: false, port: 70000, key: "k", allowed: "")); wait(b, .failed("port"))
        first.apply(.init(enabled: false, lan: false, port: port, key: "k", allowed: "")); wait(a, .off)
        second.apply(.init(enabled: true, lan: false, port: port, key: "k", allowed: "")); wait(b, .running)
        second.apply(.init(enabled: false, lan: false, port: port, key: "k", allowed: "")); wait(b, .off)
    }

    @MainActor func testTurningWebAccessOffWorksWithoutNewReadings() {
        // No sampling runs here, which is the same situation as pausing readings.
        let p = Preferences()
        let keys = ["webEnabled", "webPort"], old = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { UserDefaults.standard.set(v, forKey: k) } }
        let port = Int.random(in: 41000...48000)
        func answers() -> Bool {
            let done = expectation(description: "request"); var ok = false
            URLSession(configuration: .ephemeral).dataTask(with: URL(string: "http://127.0.0.1:\(port)/")!) { _, r, _ in ok = r != nil; done.fulfill() }.resume()
            wait(for: [done], timeout: 5); return ok
        }
        p.webPort = port
        p.webEnabled = true; Thread.sleep(forTimeInterval: 0.5); XCTAssertTrue(answers())
        p.webEnabled = false; Thread.sleep(forTimeInterval: 0.3); XCTAssertFalse(answers())
    }

    func testSwitchingToTheLocalNetworkKeepsTheSamePort() {
        let port = Int.random(in: 41000...48000)
        let (server, box) = make()
        for lan in [false, true, false] {
            server.apply(.init(enabled: true, lan: lan, port: port, key: "k", allowed: ""))
            wait(box, .running)
        }
        server.apply(.init(enabled: false, lan: false, port: port, key: "k", allowed: "")); wait(box, .off)
    }
}
