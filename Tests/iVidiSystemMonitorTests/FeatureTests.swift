import XCTest
@testable import iVidiSystemMonitor

final class FeatureTests: XCTestCase {
    func testCSVQuotesAndBlocksFormulas() {
        XCTAssertEqual(CSVExporter.field("Chrome"), "\"Chrome\"")
        XCTAssertEqual(CSVExporter.field("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVExporter.field("=HYPERLINK(1)"), "\"'=HYPERLINK(1)\"")
        let csv = CSVExporter.history([Sample(date: Date(timeIntervalSince1970: 0), cpu: 0.5, memory: 0.25, download: 10, upload: 2, gpu: 0.1)])
        XCTAssertEqual(csv.split(separator: "\n").last, "1970-01-01T00:00:00Z,50.0,25.0,10.0,10,2")
    }

    func testBatteryHealthAndRouteParsing() {
        XCTAssertEqual(BatteryMath.health(full: 5720, design: 6249)!, 0.915, accuracy: 0.001)
        XCTAssertNil(BatteryMath.health(full: nil, design: 6249))
        XCTAssertEqual(BatteryMath.health(full: 7000, design: 6249), 1)
        let route = "   route to: default\ndestination: default\n    gateway: 192.168.1.1\n  interface: en0\n"
        XCTAssertEqual(RouteParser.value("gateway", in: route), "192.168.1.1")
        XCTAssertEqual(RouteParser.value("interface", in: route), "en0")
        XCTAssertNil(RouteParser.value("gateway", in: "interface: utun5"))
    }

    func testAlertsNeedSustainAndRespectCooldown() {
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(AlertEngine.shouldFire(active: true, since: t0, lastSent: nil, now: t0.addingTimeInterval(10), sustain: 30, cooldown: 900))
        XCTAssertTrue(AlertEngine.shouldFire(active: true, since: t0, lastSent: nil, now: t0.addingTimeInterval(31), sustain: 30, cooldown: 900))
        XCTAssertFalse(AlertEngine.shouldFire(active: true, since: t0, lastSent: t0.addingTimeInterval(31), now: t0.addingTimeInterval(200), sustain: 30, cooldown: 900))
        XCTAssertFalse(AlertEngine.shouldFire(active: false, since: t0, lastSent: nil, now: t0.addingTimeInterval(100), sustain: 30, cooldown: 900))
    }

    func testWebAuth() {
        XCTAssertTrue(WebAuth.keyMatches("abc123", "abc123"))
        XCTAssertFalse(WebAuth.keyMatches("abc124", "abc123"))
        XCTAssertFalse(WebAuth.keyMatches("", ""))
        XCTAssertFalse(WebAuth.keyMatches("abc", "abc123"))
        XCTAssertTrue(WebAuth.ipAllowed("192.168.1.5", allowed: []))
        XCTAssertFalse(WebAuth.ipAllowed("192.168.1.5", allowed: ["192.168.1.6"]))
        XCTAssertTrue(WebAuth.ipAllowed("127.0.0.1", allowed: ["192.168.1.6"]))
    }

    func testMachTimeConversion() {
        XCTAssertEqual(ProcessSampler.toNanos(24, (125, 3)), 1000)
        XCTAssertEqual(ProcessSampler.toNanos(1000, (1, 1)), 1000)
    }

    func testPerAppSamplingIsSane() {
        let sampler = ProcessSampler()
        _ = sampler.sample(cores: 4)
        Thread.sleep(forTimeInterval: 0.3)
        let apps = sampler.sample(cores: 4)
        XCTAssertTrue(apps.allSatisfy { $0.cpu >= 0 && $0.memory > 0 })
        XCTAssertTrue(apps.allSatisfy { $0.cpu < Double(ProcessInfo.processInfo.activeProcessorCount) + 0.5 })
    }

    func testSystemInfoReadsWithoutCrashing() {
        for gpu in SystemInfo.gpus() { XCTAssertTrue((0...1).contains(gpu.utilization)) }
        if let b = SystemInfo.battery(), let h = b.health { XCTAssertTrue((0...1).contains(h)) }
        _ = SystemInfo.addresses()
    }

    func testWebServerRequiresKeyAndServesJSON() throws {
        let port = Int.random(in: 20000...40000)
        let server = WebServer.shared
        server.apply(.init(enabled: true, lan: false, port: port, key: "secretkey", allowed: ""))
        defer { server.apply(.init(enabled: false, lan: false, port: port, key: "secretkey", allowed: "")) }
        server.update(metrics: Data("{\"cpu\":0.5}".utf8), apps: Data("[]".utf8))
        Thread.sleep(forTimeInterval: 0.5)
        func get(_ path: String, key: String?) throws -> (Int, String) {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!, timeoutInterval: 5)
            if let key { request.setValue(key, forHTTPHeaderField: "X-API-Key") }
            let done = expectation(description: path)
            var result: (Int, String) = (0, "")
            URLSession.shared.dataTask(with: request) { data, response, _ in
                result = ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data ?? Data(), as: UTF8.self)); done.fulfill()
            }.resume()
            wait(for: [done], timeout: 6)
            return result
        }
        XCTAssertEqual(try get("/api/metrics", key: nil).0, 401)
        XCTAssertEqual(try get("/api/metrics", key: "wrongkey1").0, 401)
        let ok = try get("/api/metrics", key: "secretkey")
        XCTAssertEqual(ok.0, 200)
        XCTAssertEqual(ok.1, "{\"cpu\":0.5}")
        XCTAssertEqual(try get("/", key: nil).0, 200)
        XCTAssertEqual(try get("/nope", key: nil).0, 404)
    }
}

final class FormattingTests: XCTestCase {
    override func tearDown() { Display.locale = Locale(identifier: "en_US") }
    func testBytesFollowTheAppLanguage() {
        Display.locale = Locale(identifier: "en_US")
        XCTAssertEqual(Display.bytes(15.68 * 1_073_741_824), "15.68 GB")
        XCTAssertEqual(Display.bytes(37 * 1024), "37 KB")
        XCTAssertEqual(Display.bytes(1.5 * 1_048_576), "1.5 MB")
        XCTAssertEqual(Display.bytes(512), "512 B")
        XCTAssertEqual(Display.bytes(24 * 1_073_741_824), "24 GB")
        XCTAssertEqual(Display.temperature(31.25), "31.3 °C")
        Display.locale = Locale(identifier: "pt_PT")
        XCTAssertEqual(Display.bytes(15.68 * 1_073_741_824), "15,68 GB")
        XCTAssertEqual(Display.temperature(31.25), "31,3 °C")
    }
}

final class PressureCleanerTests: XCTestCase {
    func testTargetIsCappedAtHalfTheRAM() {
        let gb = 1_073_741_824.0
        XCTAssertEqual(PressureCleaner.target(free: 2 * gb, cache: 4 * gb, physical: 24 * gb), 2 * gb + 3.6 * gb, accuracy: 1)
        XCTAssertEqual(PressureCleaner.target(free: 10 * gb, cache: 10 * gb, physical: 16 * gb), 8 * gb, accuracy: 1)
        XCTAssertEqual(PressureCleaner.target(free: 0, cache: 0, physical: 16 * gb), 0)
    }
    func testStopsWhenAppMemoryIsCompressed() {
        XCTAssertFalse(PressureCleaner.shouldStop(compressedPages: 10_000, pageSize: 16384))
        XCTAssertTrue(PressureCleaner.shouldStop(compressedPages: 40_000, pageSize: 16384))
    }
    func testStatsAreReadable() {
        let s = PressureCleaner.stats()
        XCTAssertNotNil(s)
        XCTAssertGreaterThan(s?.free ?? 0, 0)
    }
}

@MainActor final class MenuBarWidthTests: XCTestCase {
    func testMenuBarItemKeepsOneWidth() {
        // The network item shows two stacked lines and is checked below.
        for metric in MenuMetric.allCases where metric != .network {
            let samples = ["5%", "55%", "100%", "…", "AC"]
            let widths = Set(samples.map { MenuBarIcon.image(symbol: metric.symbol, value: $0, reserve: metric.widestValue).size.width })
            XCTAssertEqual(widths.count, 1, "\(metric) changed width: \(widths)")
        }
        let rates = ["0 B/s", "6 KB/s", "1023 KB/s", "120.5 MB/s"]
        let stacked = Set(rates.flatMap { up in rates.map { down in
            MenuBarIcon.image(lines: [("arrow.up", up), ("arrow.down", down)], reserve: MenuMetric.network.widestValue).size.width
        } })
        XCTAssertEqual(stacked.count, 1, "network changed width: \(stacked)")
    }
}
