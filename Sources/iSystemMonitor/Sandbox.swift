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
        var vm = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size)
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

    @discardableResult
    static func run(timeLimit: TimeInterval = 12) -> Bool {
        guard let start = stats() else { return false }
        let page = Double(vm_kernel_page_size)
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
            let stride = Int(vm_kernel_page_size)
            while offset < chunk { block.storeBytes(of: 1, toByteOffset: offset, as: UInt8.self); offset += stride }
            reserved += Double(chunk)
            if let now = stats(), shouldStop(compressedPages: now.compressions &- start.compressions, pageSize: page) { break }
        }
        sandboxLog.info("pressure clean reserved \(Int(reserved / 1_048_576), privacy: .public) MB")
        return true
    }
}
