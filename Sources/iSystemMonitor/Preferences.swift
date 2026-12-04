import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case overview, processor, memory, storage, network, battery, apps, settings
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
        case .settings: return "slider.horizontal.3"
        }
    }
    func title(_ p: Preferences) -> String {
        switch self {
        case .overview: return p.t("Visão geral", "Overview")
        case .processor: return p.t("Processador", "Processor")
        case .memory: return p.t("Memória", "Memory")
        case .storage: return p.t("Armazenamento", "Storage")
        case .network: return p.t("Rede", "Network")
        case .battery: return p.t("Energia", "Power")
        case .apps: return p.t("Aplicações", "Apps")
        case .settings: return p.t("Definições", "Settings")
        }
    }
}

final class Preferences: ObservableObject {
    static let shared = Preferences()
    @Published var language: String { didSet { UserDefaults.standard.set(language, forKey: "language") } }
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
    @Published var webEnabled: Bool { didSet { UserDefaults.standard.set(webEnabled, forKey: "webEnabled") } }
    @Published var webLAN: Bool { didSet { UserDefaults.standard.set(webLAN, forKey: "webLAN") } }
    @Published var webPort: Int { didSet { UserDefaults.standard.set(webPort, forKey: "webPort") } }
    @Published var webAllowedIPs: String { didSet { UserDefaults.standard.set(webAllowedIPs, forKey: "webAllowedIPs") } }
    @Published var largeFileMinimum: Double { didSet { UserDefaults.standard.set(largeFileMinimum, forKey: "largeFileMinimum") } }
    @Published private(set) var webKey: String
    init() {
        let d = UserDefaults.standard
        language = d.string(forKey: "language") ?? (Locale.preferredLanguages.first?.hasPrefix("pt") == true ? "pt-PT" : "en")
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
        webKey = d.string(forKey: "webKey") ?? Preferences.newKey()
        d.set(webKey, forKey: "webKey")
    }

    func regenerateWebKey() { webKey = Preferences.newKey(); UserDefaults.standard.set(webKey, forKey: "webKey") }

    static func newKey() -> String {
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
    func t(_ pt: String, _ en: String) -> String { language == "pt-PT" ? pt : en }
    var scheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
}

enum Display {
    static func bytes(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, min(value, Double(Int64.max / 2)))), countStyle: .binary)
    }
    static func rate(_ value: Double) -> String { bytes(value) + "/s" }
    static func percent(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        return "\(minutes / 1440)d \((minutes / 60) % 24)h \(minutes % 60)m"
    }
}
