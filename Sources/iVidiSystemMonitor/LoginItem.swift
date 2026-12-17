import AppKit
import ServiceManagement
import os

private let loginLog = Logger(subsystem: "dev.ividi.iSystemMonitor", category: "login")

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
            loginLog.error("login item not changed: \(error.localizedDescription, privacy: .public) (\((error as NSError).code, privacy: .public))")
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
    func applyDockIcon(_ visible: Bool, activate: Bool = true) {
        guard NSApp != nil else { return }
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
        if !visible && activate { NSApp.activate(ignoringOtherApps: true) }
    }

    /// True when macOS opened the app as a login item. Only valid while the app is launching.
    static var openedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
    }
}
