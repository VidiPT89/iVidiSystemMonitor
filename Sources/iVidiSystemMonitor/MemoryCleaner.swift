import Foundation
import Darwin
import os

private let log = Logger(subsystem: "dev.ividi.iSystemMonitor", category: "cleaner")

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

    /// True when a sudoers rule lets this user run only /usr/sbin/purge without a password.
    @Published private(set) var passwordless = false
    @Published private(set) var configuring = false
    @Published private(set) var setupFailed = false
    nonisolated static let ruleFile = "/etc/sudoers.d/isystemmonitor-purge"

    private init() {
        // In the sandbox the cleanup never needs a password, so the app behaves as if the rule were set.
        if AppEnvironment.sandboxed { passwordless = true } else { refreshPasswordless() }
    }

    /// Set only when the user turns the password-free option off in Settings.
    private var optedOut: Bool { UserDefaults.standard.bool(forKey: "passwordlessOptOut") }

    var shouldRemember: Bool { !AppEnvironment.sandboxed && !passwordless && !optedOut }

    func clean() {
        guard !running, !DeepCleaner.shared.running else { return }
        resetTask?.cancel()
        phase = .cleaning
        let remember = shouldRemember
        if remember { configuring = true; setupFailed = false }
        let quiet = passwordless
        let before = MemoryStats.freeBytes()
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Self.performPurge(quiet: quiet, remember: remember)
            let after = MemoryStats.freeBytes()
            DispatchQueue.main.async {
                switch outcome {
                case .success: self.finish(.success(freed: MemoryStats.freed(before: before, after: after)))
                case .cancelled: self.finish(.cancelled)
                default: self.finish(.failed)
                }
                self.purgeFinished(remembered: remember, outcome: outcome)
            }
        }
    }

    /// Called after any purge (quick or deep) to refresh the password-free state.
    func purgeFinished(remembered: Bool, outcome: Phase) {
        guard remembered else { return }
        configuring = false
        if outcome == .failed { setupFailed = true }
        refreshPasswordless()
    }

    func beginRemembering() { configuring = true; setupFailed = false }

    /// Runs /usr/sbin/purge: silently through the sudoers rule when present, otherwise with one
    /// macOS admin prompt that can also install the rule so later runs are silent.
    nonisolated static func performPurge(quiet: Bool, remember: Bool) -> Phase {
        if AppEnvironment.sandboxed { return PressureCleaner.run() ? .success(freed: 0) : .failed }
        if quiet, run("/usr/bin/sudo", ["-n", "/usr/sbin/purge"]) {
            log.info("purge ran without password")
            return .success(freed: 0)
        }
        if remember, let install = installCommand() {
            let outcome = runAsAdmin("/usr/sbin/purge; " + install)
            log.info("purge and remember finished: \(String(describing: outcome), privacy: .public)")
            return outcome
        }
        return runAsAdmin("/usr/sbin/purge")
    }

    nonisolated static func run(_ path: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    nonisolated static func installCommand() -> String? {
        let user = NSUserName()
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return nil }
        return "umask 077; f=$(/usr/bin/mktemp /tmp/ividisystemmonitor.XXXXXX) || exit 1; /usr/bin/printf '%s ALL=(root) NOPASSWD: /usr/sbin/purge\\n' '\(user)' > \"$f\"; if /usr/sbin/visudo -cf \"$f\" >/dev/null; then /bin/chmod 440 \"$f\"; /usr/sbin/chown root:wheel \"$f\"; /bin/mv \"$f\" \(ruleFile); else /bin/rm -f \"$f\"; exit 1; fi"
    }

    /// Installs or removes the sudoers rule. macOS asks for the password once for this change.
    func setPasswordless(_ enabled: Bool) {
        guard !AppEnvironment.sandboxed, !configuring, enabled != passwordless else { return }
        guard let install = Self.installCommand() else { setupFailed = true; return }
        configuring = true; setupFailed = false
        UserDefaults.standard.set(!enabled, forKey: "passwordlessOptOut")
        let command = enabled
            ? install
            : "/bin/rm -f \(Self.ruleFile)"
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Self.runAsAdmin(command)
            DispatchQueue.main.async {
                self.configuring = false
                if outcome == .failed { self.setupFailed = true }
                self.refreshPasswordless()
            }
        }
    }
    func refreshPasswordless() {
        guard !AppEnvironment.sandboxed else { return }
        DispatchQueue.global(qos: .utility).async {
            // -l only checks the permission; it does not run purge.
            let allowed = FileManager.default.fileExists(atPath: Self.ruleFile) && Self.run("/usr/bin/sudo", ["-n", "-l", "/usr/sbin/purge"])
            log.info("password-free rule active: \(allowed, privacy: .public)")
            DispatchQueue.main.async { self.passwordless = allowed }
        }
    }

    nonisolated static func appleScript(_ shell: String, admin: Bool) -> String {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\"" + (admin ? " with administrator privileges" : "")
    }

    nonisolated private static func runAsAdmin(_ shell: String) -> Phase {
        guard let script = NSAppleScript(source: appleScript(shell, admin: true)) else { return .failed }
        var error: NSDictionary?
        _ = script.executeAndReturnError(&error)
        guard let error else { return .success(freed: 0) }
        log.error("admin script failed: \(String(describing: error[NSAppleScript.errorMessage] ?? error), privacy: .public)")
        return (error[NSAppleScript.errorNumber] as? Int) == -128 ? .cancelled : .failed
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
    static let pageSize: Int = {
        var size: vm_size_t = 0
        return host_page_size(mach_host_self(), &size) == KERN_SUCCESS ? Int(size) : Int(getpagesize())
    }()

    static func read() -> vm_statistics64_data_t? {
        var vm = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        return result == KERN_SUCCESS ? vm : nil
    }

    /// Free pages, which grow when purge drops the file cache.
    static func freeBytes() -> Double { read().map { Double($0.free_count) * Double(pageSize) } ?? 0 }

    static func freed(before: Double, after: Double) -> Double { max(0, after - before) }
}
