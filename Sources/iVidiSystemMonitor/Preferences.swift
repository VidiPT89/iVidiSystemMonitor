import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case overview, processor, memory, storage, network, battery, apps, history, settings
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .processor: return "cpu"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        case .network: return "network"
        case .battery: return "battery.100percent"
        case .apps: return "square.stack.3d.up"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }
    @MainActor func title(_ p: Preferences) -> String {
        switch self {
        case .overview: return p.t("Visão geral", "Overview")
        case .processor: return p.t("Processador", "Processor")
        case .memory: return p.t("Memória", "Memory")
        case .storage: return p.t("Armazenamento", "Storage")
        case .network: return p.t("Rede", "Network")
        case .battery: return p.t("Energia", "Power")
        case .apps: return p.t("Aplicações", "Apps")
        case .history: return p.t("Histórico", "History")
        case .settings: return p.t("Definições", "Settings")
        }
    }
}

@MainActor final class Preferences: ObservableObject {
    static let shared = Preferences()
    @Published var language: String { didSet { UserDefaults.standard.set(language, forKey: "language"); Display.locale = locale; AlertEngine.shared.updateActions() } }
    @Published var appearance: String { didSet { UserDefaults.standard.set(appearance, forKey: "appearance") } }
    @Published var interval: Double { didSet { UserDefaults.standard.set(interval, forKey: "interval") } }
    @Published var showCPU: Bool { didSet { UserDefaults.standard.set(showCPU, forKey: "showCPU") } }
    @Published var showMemory: Bool { didSet { UserDefaults.standard.set(showMemory, forKey: "showMemory") } }
    @Published var showDisk: Bool { didSet { UserDefaults.standard.set(showDisk, forKey: "showDisk") } }
    @Published var showNetwork: Bool { didSet { UserDefaults.standard.set(showNetwork, forKey: "showNetwork") } }
    @Published var reduceMotion: Bool { didSet { UserDefaults.standard.set(reduceMotion, forKey: "reduceMotion") } }
    @Published var confirmBeforeCleaning: Bool { didSet { UserDefaults.standard.set(confirmBeforeCleaning, forKey: "confirmBeforeCleaning") } }
    @Published var globalShortcut: Bool { didSet { UserDefaults.standard.set(globalShortcut, forKey: "globalShortcut"); GlobalHotKey.shared.setEnabled(globalShortcut) } }
    @Published var showBattery: Bool { didSet { UserDefaults.standard.set(showBattery, forKey: "showBattery") } }
    @Published var showGPU: Bool { didSet { UserDefaults.standard.set(showGPU, forKey: "showGPU") } }
    @Published var alertsEnabled: Bool { didSet { UserDefaults.standard.set(alertsEnabled, forKey: "alertsEnabled") } }
    @Published var alertCPU: Double { didSet { UserDefaults.standard.set(alertCPU, forKey: "alertCPU") } }
    @Published var alertMemory: Double { didSet { UserDefaults.standard.set(alertMemory, forKey: "alertMemory") } }
    @Published var alertDisk: Double { didSet { UserDefaults.standard.set(alertDisk, forKey: "alertDisk") } }
    @Published var alertBattery: Double { didSet { UserDefaults.standard.set(alertBattery, forKey: "alertBattery") } }
    @Published var alertThermal: Bool { didSet { UserDefaults.standard.set(alertThermal, forKey: "alertThermal") } }
    @Published var webEnabled: Bool { didSet { UserDefaults.standard.set(webEnabled, forKey: "webEnabled"); applyWeb() } }
    @Published var webLAN: Bool { didSet { UserDefaults.standard.set(webLAN, forKey: "webLAN"); applyWeb() } }
    @Published var webPort: Int { didSet { UserDefaults.standard.set(webPort, forKey: "webPort"); applyWeb() } }
    @Published var webAllowedIPs: String { didSet { UserDefaults.standard.set(webAllowedIPs, forKey: "webAllowedIPs"); applyWeb() } }
    @Published var largeFileMinimum: Double { didSet { UserDefaults.standard.set(largeFileMinimum, forKey: "largeFileMinimum") } }
    @Published var showInDock: Bool { didSet { UserDefaults.standard.set(showInDock, forKey: "showInDock"); AppPresence.shared.applyDockIcon(showInDock) } }
    @Published var keepHistory: Bool { didSet { UserDefaults.standard.set(keepHistory, forKey: "keepHistory") } }
    @Published private(set) var webKey: String
    init() {
        let d = UserDefaults.standard
        // English by default; Portuguese only when the user picks it in Settings.
        language = d.string(forKey: "language") ?? "en"
        appearance = d.string(forKey: "appearance") ?? "system"
        interval = [1.0, 2.0, 5.0].contains(d.double(forKey: "interval")) ? d.double(forKey: "interval") : 2
        showCPU = d.object(forKey: "showCPU") as? Bool ?? true
        showMemory = d.object(forKey: "showMemory") as? Bool ?? true
        showDisk = d.object(forKey: "showDisk") as? Bool ?? true
        showNetwork = d.object(forKey: "showNetwork") as? Bool ?? true
        reduceMotion = d.bool(forKey: "reduceMotion")
        confirmBeforeCleaning = d.object(forKey: "confirmBeforeCleaning") as? Bool ?? true
        globalShortcut = d.object(forKey: "globalShortcut") as? Bool ?? true
        showBattery = d.object(forKey: "showBattery") as? Bool ?? true
        showGPU = d.object(forKey: "showGPU") as? Bool ?? true
        alertsEnabled = d.object(forKey: "alertsEnabled") as? Bool ?? false
        alertCPU = d.object(forKey: "alertCPU") as? Double ?? 0.9
        alertMemory = d.object(forKey: "alertMemory") as? Double ?? 0.9
        alertDisk = d.object(forKey: "alertDisk") as? Double ?? 0.9
        alertBattery = d.object(forKey: "alertBattery") as? Double ?? 0.15
        alertThermal = d.object(forKey: "alertThermal") as? Bool ?? true
        webEnabled = d.object(forKey: "webEnabled") as? Bool ?? false
        webLAN = d.object(forKey: "webLAN") as? Bool ?? false
        webPort = d.object(forKey: "webPort") as? Int ?? 8089
        webAllowedIPs = d.object(forKey: "webAllowedIPs") as? String ?? ""
        largeFileMinimum = d.object(forKey: "largeFileMinimum") as? Double ?? 500_000_000
        keepHistory = d.object(forKey: "keepHistory") as? Bool ?? true
        showInDock = d.object(forKey: "showInDock") as? Bool ?? true
        webKey = d.string(forKey: "webKey") ?? Preferences.newKey()
        d.set(webKey, forKey: "webKey")
        Display.locale = locale
    }

    func regenerateWebKey() { webKey = Preferences.newKey(); UserDefaults.standard.set(webKey, forKey: "webKey"); applyWeb() }

    var webConfig: WebServer.Config { .init(enabled: webEnabled, lan: webLAN, port: webPort, key: webKey, allowed: webAllowedIPs) }
    /// Applied at once, so turning web access off works even while readings are paused.
    private func applyWeb() { WebServer.shared.apply(webConfig) }

    /// True when at least one metric is in the menu bar. Battery and GPU do not count on a Mac without them.
    var hasMenuBarItem: Bool { Self.hasMenuBarItem(always: [showCPU, showMemory, showDisk, showNetwork], battery: showBattery && SystemInfo.hasBattery, gpu: showGPU && SystemInfo.hasGPU) }
    nonisolated static func hasMenuBarItem(always: [Bool], battery: Bool, gpu: Bool) -> Bool { always.contains(true) || battery || gpu }

    nonisolated static func newKey() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
    /// MenuBarExtra writes isInserted back on every update; writing only real changes, outside the
    /// view update, avoids an endless publish/redraw loop.
    func menuBarBinding(_ key: ReferenceWritableKeyPath<Preferences, Bool>, when available: Bool = true) -> Binding<Bool> {
        Binding(get: { available && self[keyPath: key] }, set: { value in
            guard available else { return }
            guard value != self[keyPath: key] else { return }
            DispatchQueue.main.async { self[keyPath: key] = value }
        })
    }
    var locale: Locale { Locale(identifier: language == "pt-PT" ? "pt_PT" : "en_US") }
    func t(_ pt: String, _ en: String) -> String { language == "pt-PT" ? pt : en }
    var scheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
}

enum Display {
    /// Follows the app's language, not the system's, so English shows "14.39 GB" and Portuguese "14,39 GB".
    nonisolated(unsafe) static var locale = Locale(identifier: "en")

    static func bytes(_ value: Double) -> String { scaled(value, base: 1024) }
    /// Disks and files use decimal units, as Finder does; memory uses binary ones.
    static func storage(_ value: Double) -> String { scaled(value, base: 1000) }
    private static func scaled(_ value: Double, base: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var amount = max(0, value)
        var index = 0
        while amount >= base && index < units.count - 1 { amount /= base; index += 1 }
        var digits = index == 0 ? 0 : index == 1 ? 0 : index == 2 ? 1 : 2
        if abs(amount - amount.rounded()) < 0.005 { digits = 0 } // "24 GB", not "24.00 GB"
        return number(amount, digits: digits) + " " + units[index]
    }
    static func rate(_ value: Double) -> String { bytes(value) + "/s" }
    static func percent(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }
    nonisolated(unsafe) private static var formatters: [String: NumberFormatter] = [:]
    private static let formatterLock = NSLock()

    static func number(_ value: Double, digits: Int) -> String {
        let key = locale.identifier + "|\(digits)"
        formatterLock.lock(); defer { formatterLock.unlock() }
        let f: NumberFormatter
        if let cached = formatters[key] { f = cached } else {
            f = NumberFormatter()
            f.locale = locale
            f.numberStyle = .decimal
            f.usesGroupingSeparator = false
            f.roundingMode = .halfUp
            f.minimumFractionDigits = digits
            f.maximumFractionDigits = digits
            formatters[key] = f
        }
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }
    static func temperature(_ celsius: Double) -> String { number(celsius, digits: 1) + " °C" }
    static func minutes(_ total: Int) -> String { total < 60 ? "\(total) min" : total % 60 == 0 ? "\(total / 60)h" : "\(total / 60)h \(total % 60)m" }
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        return "\(minutes / 1440)d \((minutes / 60) % 24)h \(minutes % 60)m"
    }
}
