import XCTest
@testable import iVidiSystemMonitor

final class MetricsTests: XCTestCase {
    func testCPUDeltasExcludeIdle() {
        XCTAssertEqual(CPUDelta.usage(previous: [10, 10, 10, 10], current: [20, 20, 80, 20]), [0.3])
    }
    func testFirstSampleAndCoreChangesHaveNoFakeReading() {
        XCTAssertEqual(CPUDelta.usage(previous: [], current: [1, 2, 3, 4]), [])
        XCTAssertEqual(CPUDelta.usage(previous: [1, 2], current: [2, 3]), [])
        XCTAssertEqual(CPUDelta.usage(previous: [1, 2, 3, 4], current: [1, 2, 3, 4]), [0])
    }
    func testCounterWrap() {
        let values = CPUDelta.usage(previous: [UInt32.max, 0, 0, 0], current: [0, 0, 1, 0])
        XCTAssertEqual(values, [0.5])
    }
    func testNetworkUsesElapsedTimeAndRejectsCounterReset() {
        XCTAssertEqual(CPUDelta.rate(previous: 100, current: 500, elapsed: 2), 200)
        XCTAssertEqual(CPUDelta.rate(previous: 500, current: 100, elapsed: 2), 0)
        XCTAssertEqual(CPUDelta.rate(previous: 100, current: 500, elapsed: 0), 0)
    }
    func testLiveMetricsStayWithinPhysicalBounds() {
        let reader = MetricsReader()
        _ = reader.read()
        Thread.sleep(forTimeInterval: 0.1)
        let sample = reader.read()
        XCTAssertTrue(sample.cpuAvailable)
        XCTAssertTrue(sample.memoryAvailable)
        XCTAssertGreaterThan(sample.memoryTotal, 0)
        XCTAssertTrue((0...1).contains(sample.cpu))
        XCTAssertTrue((0...1).contains(sample.memoryFraction))
        XCTAssertGreaterThanOrEqual(sample.download, 0)
        XCTAssertTrue(sample.cores.allSatisfy { (0...1).contains($0) })
    }
    func testCleanupReportsOnlyGainedFreeMemory() {
        XCTAssertEqual(MemoryStats.freed(before: 100, after: 400), 300)
        XCTAssertEqual(MemoryStats.freed(before: 400, after: 100), 0)
        XCTAssertGreaterThan(MemoryStats.reclaimableBytes(), 0)
    }
    func testPasswordlessRuleScriptSurvivesAppleScriptQuoting() throws {
        // Same script the app runs as admin, pointed at a temp file and without chown, run unprivileged.
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("ividisystemmonitor-rule-\(UUID().uuidString)").path
        let shell = try XCTUnwrap(MemoryCleaner.installCommand())
            .replacingOccurrences(of: "/usr/sbin/chown root:wheel \"$f\"; ", with: "")
            .replacingOccurrences(of: MemoryCleaner.ruleFile, with: target)
        var error: NSDictionary?
        _ = NSAppleScript(source: MemoryCleaner.appleScript(shell, admin: false))?.executeAndReturnError(&error)
        XCTAssertNil(error)
        defer { try? FileManager.default.removeItem(atPath: target) }
        XCTAssertEqual(try String(contentsOfFile: target, encoding: .utf8), "\(NSUserName()) ALL=(root) NOPASSWD: /usr/sbin/purge\n")
    }
    func testHelperProcessesCountTowardsTheirApp() {
        let bundles: [(pid_t, String)] = [(1, "/Applications/Browser.app/"), (2, "/Applications/Browser.app/Contents/Apps/Inner.app/"), (3, "/Applications/Editor.app/")]
        XCTAssertEqual(DeepCleaner.owner(of: "/Applications/Browser.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", in: bundles), 1)
        XCTAssertEqual(DeepCleaner.owner(of: "/Applications/Browser.app/Contents/Apps/Inner.app/Contents/MacOS/Inner", in: bundles), 2)
        XCTAssertNil(DeepCleaner.owner(of: "/Applications/Browser Beta.app/Contents/MacOS/Browser", in: bundles))
        XCTAssertNil(DeepCleaner.owner(of: "/usr/libexec/daemon", in: bundles))
    }
    func testAppFootprintsAreSortedAndPositive() {
        let apps = DeepCleaner.appFootprints()
        XCTAssertTrue(apps.allSatisfy { $0.bytes > 0 })
        XCTAssertEqual(apps.map(\.bytes), apps.map(\.bytes).sorted(by: >))
        for app in apps.prefix(5) { print("footprint", app.name, Int(app.bytes / 1_048_576), "MB") }
    }
}
