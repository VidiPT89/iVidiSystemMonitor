import AppKit
import ServiceManagement

/// Open at login through the system's login items, plus the optional Dock icon.
@MainActor final class AppPresence: ObservableObject {
    static let shared = AppPresence()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var needsApproval = SMAppService.mainApp.status == .requiresApproval
    @Published private(set) var loginError = false

    func setLaunchAtLogin(_ on: Bool) {
        loginError = false
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = true
        }
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Hiding the Dock icon turns the app into a menu bar utility; the dashboard still opens from the menu bar.
    func applyDockIcon(_ visible: Bool) {
        guard NSApp != nil else { return }
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
        if !visible { NSApp.activate(ignoringOtherApps: true) }
    }

    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.1.0"
    }
}
