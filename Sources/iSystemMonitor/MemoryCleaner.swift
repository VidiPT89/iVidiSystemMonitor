import Foundation

@MainActor final class MemoryCleaner: ObservableObject {
    enum Outcome { case success, cancelled, failed }
    @Published var running = false
    @Published var outcome: Outcome?
    func clean() {
        guard !running else { return }
        running = true; outcome = nil
        // Fixed command only. macOS owns the authentication prompt; no credentials are stored.
        DispatchQueue.global(qos: .utility).async {
            let script = NSAppleScript(source: "do shell script \"/usr/sbin/purge\" with administrator privileges")
            var error: NSDictionary?
            _ = script?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            let result: Outcome = script == nil ? .failed : error == nil ? .success : code == -128 ? .cancelled : .failed
            DispatchQueue.main.async { self.running = false; self.outcome = result }
        }
    }
}
