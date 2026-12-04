import Foundation
import Darwin

/// Shared by the dashboard, the menu bar panel, the Dock menu and the global shortcut,
/// so every entry point shows the same live state.
@MainActor final class MemoryCleaner: ObservableObject {
    static let shared = MemoryCleaner()

    enum Phase: Hashable {
        case idle
        case cleaning
        case success(freed: Double)
        case cancelled
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    var running: Bool { phase == .cleaning }
    private var resetTask: Task<Void, Never>?

    func clean() {
        guard !running else { return }
        resetTask?.cancel()
        phase = .cleaning
        let before = MemoryStats.reclaimableBytes()
        // Fixed command only. macOS owns the authentication prompt; no credentials are stored.
        DispatchQueue.global(qos: .utility).async {
            let script = NSAppleScript(source: "do shell script \"/usr/sbin/purge\" with administrator privileges")
            var error: NSDictionary?
            _ = script?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            let after = MemoryStats.reclaimableBytes()
            DispatchQueue.main.async {
                if script == nil { self.finish(.failed) }
                else if error == nil { self.finish(.success(freed: MemoryStats.freed(before: before, after: after))) }
                else { self.finish(code == -128 ? .cancelled : .failed) }
            }
        }
    }

    private func finish(_ result: Phase) {
        phase = result
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled else { return }
            self?.phase = .idle
        }
    }
}

enum MemoryStats {
    /// Free pages, which grow when purge drops the file cache.
    static func reclaimableBytes() -> Double {
        var vm = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(vm.free_count) * Double(vm_kernel_page_size)
    }

    static func freed(before: Double, after: Double) -> Double { max(0, after - before) }
}
