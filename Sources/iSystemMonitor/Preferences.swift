import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case overview, processor, memory, storage, network, battery, settings
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .processor: return "cpu"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        case .network: return "network"
        case .battery: return "battery.100percent"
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
    }
    /// MenuBarExtra writes isInserted back on every update; writing only real changes, outside the
    /// view update, avoids an endless publish/redraw loop.
    func menuBarBinding(_ key: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool> {
        Binding(get: { self[keyPath: key] }, set: { value in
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
