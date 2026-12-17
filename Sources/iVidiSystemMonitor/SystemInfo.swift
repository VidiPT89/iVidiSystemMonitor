import Foundation
import IOKit
import Darwin

struct BatteryHealth: Equatable {
    var cycles: Int?
    var health: Double?          // full charge capacity / design capacity
    var designCapacity: Int?     // mAh
    var fullCapacity: Int?       // mAh
    var temperature: Double?     // °C
}

struct GPUInfo: Equatable {
    var name: String
    var utilization: Double      // 0...1
    var memoryInUse: Double      // bytes
}

struct NetworkAddresses: Equatable {
    var local: [(name: String, address: String)] = []
    var gateway: String?
    var routeInterface: String?
    static func == (a: Self, b: Self) -> Bool {
        a.gateway == b.gateway && a.routeInterface == b.routeInterface && a.local.map { $0.name + $0.address } == b.local.map { $0.name + $0.address }
    }
}

enum SystemInfo {
    /// Decided once at launch so menu bar items are created in their declared order.
    static let hasGPU = !gpus().isEmpty
    static let hasBattery = battery() != nil
    private static func registryProperties(_ className: String) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [[String: Any]] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS, let dict = props?.takeRetainedValue() as? [String: Any] {
                result.append(dict)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return result
    }

    static func battery() -> BatteryHealth? {
        guard let p = registryProperties("AppleSmartBattery").first else { return nil }
        let data = p["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? { (p[key] as? Int) ?? (data[key] as? Int) }
        let design = int("DesignCapacity")
        let full = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity")
        return BatteryHealth(
            cycles: int("CycleCount"),
            health: BatteryMath.health(full: full, design: design),
            designCapacity: design,
            fullCapacity: full,
            temperature: (p["Temperature"] as? Int).map { Double($0) / 100 }
        )
    }

    static func gpus() -> [GPUInfo] {
        registryProperties("IOAccelerator").compactMap { p in
            guard let stats = p["PerformanceStatistics"] as? [String: Any], let used = stats["Device Utilization %"] as? Int else { return nil }
            let name = (p["model"] as? String) ?? (p["IOClass"] as? String) ?? "GPU"
            let memory = (stats["In use system memory"] as? Int) ?? (stats["vramUsedBytes"] as? Int) ?? 0
            return GPUInfo(name: name, utilization: min(1, max(0, Double(used) / 100)), memoryInUse: Double(memory))
        }
    }

    /// Bytes read and written since startup by physical disks. Mounted disk images are skipped:
    /// their data is already counted on the disk that holds the image.
    static func diskBytes() -> Traffic {
        var total = Traffic()
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return total }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
                defer { IOObjectRelease(parent) }
                let name = IOObjectCopyClass(parent)?.takeRetainedValue() as String? ?? ""
                if name.contains("DiskImage") || name.contains("HDIX") { continue }
            }
            guard let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
            total.received += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            total.sent += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return total
    }

    static func addresses() -> NetworkAddresses {
        var result = NetworkAddresses()
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0 {
            var cursor = list
            while let item = cursor {
                let a = item.pointee
                let name = String(cString: a.ifa_name)
                if a.ifa_flags & UInt32(IFF_UP) != 0, a.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                   let addr = a.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET), name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        result.local.append((name, String(cString: host)))
                    }
                }
                cursor = a.ifa_next
            }
            freeifaddrs(list)
        }
        // The routing socket is not available in the App Sandbox.
        guard !AppEnvironment.sandboxed else { return result }
        let route = run("/sbin/route", ["-n", "get", "default"])
        result.gateway = RouteParser.value("gateway", in: route)
        result.routeInterface = RouteParser.value("interface", in: route)
        return result
    }

    private static func run(_ path: String, _ args: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Public IP, fetched only when the user asks for it.
    static func publicIP() async -> String? {
        guard let url = URL(string: "https://api.ipify.org") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("iVidiSystemMonitor", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count <= 45 && text.allSatisfy({ $0.isHexDigit || $0 == "." || $0 == ":" }) ? text : nil
    }
}

enum BatteryMath {
    static func health(full: Int?, design: Int?) -> Double? {
        guard let full, let design, design > 0, full > 0 else { return nil }
        return min(1, Double(full) / Double(design))
    }
}

enum RouteParser {
    static func value(_ key: String, in output: String) -> String? {
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == key, !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }
}
