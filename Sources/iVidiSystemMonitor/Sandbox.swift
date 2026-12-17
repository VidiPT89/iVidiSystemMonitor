import Foundation
import Darwin
import os

private let sandboxLog = Logger(subsystem: "dev.ividi.iSystemMonitor", category: "cleaner")

/// The Mac App Store build runs in the App Sandbox, where administrator commands such as
/// /usr/sbin/purge are not allowed. Features adapt at runtime instead of through build flags.
enum AppEnvironment {
    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
}

/// Frees memory without administrator rights: memory is briefly reserved so macOS releases cached
/// files and compresses idle memory to make room, then handed straight back. It stops once macOS
/// has compressed about 512 MB during the run and never takes more than half of the physical RAM.
enum PressureCleaner {
    struct VM { var free: Double; var cache: Double; var compressions: UInt64 }

    static func stats() -> VM? {
        guard let vm = MemoryStats.read() else { return nil }
        let page = Double(MemoryStats.pageSize)
        return VM(free: Double(vm.free_count) * page,
                  cache: Double(vm.external_page_count + vm.purgeable_count) * page,
                  compressions: vm.compressions)
    }

    /// How much to reserve: free memory plus most of the cache, capped at half the RAM.
    static func target(free: Double, cache: Double, physical: Double) -> Double {
        max(0, min(free + cache * 0.9, physical * 0.5))
    }

    /// Stop once macOS has compressed a meaningful amount of memory during the run. Measured on a
    /// 24 GB Mac: 64 MB stopped almost at once (+0.3 GB free), 512 MB gave +2.4 GB in 1.5 s.
    static func shouldStop(compressedPages: UInt64, pageSize: Double) -> Bool {
        Double(compressedPages) * pageSize > 512 * 1_048_576
    }

    static func run(timeLimit: TimeInterval = 12) -> Bool {
        guard let start = stats() else { return false }
        let page = Double(MemoryStats.pageSize)
        let goal = target(free: start.free, cache: start.cache, physical: Double(ProcessInfo.processInfo.physicalMemory))
        let chunk = 128 * 1_048_576
        var blocks: [UnsafeMutableRawPointer] = []
        var reserved = 0.0
        let deadline = Date().addingTimeInterval(timeLimit)
        defer { for block in blocks { munmap(block, chunk) } }
        while reserved < goal, Date() < deadline {
            guard let block = mmap(nil, chunk, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0), block != MAP_FAILED else { break }
            blocks.append(block)
            // Touch one byte per page so the memory is really committed.
            var offset = 0
            let stride = MemoryStats.pageSize
            while offset < chunk { block.storeBytes(of: 1, toByteOffset: offset, as: UInt8.self); offset += stride }
            reserved += Double(chunk)
            if let now = stats(), shouldStop(compressedPages: now.compressions &- start.compressions, pageSize: page) { break }
        }
        sandboxLog.info("pressure clean reserved \(Int(reserved / 1_048_576), privacy: .public) MB")
        return true
    }
}
