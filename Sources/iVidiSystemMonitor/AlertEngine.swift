import AppKit
import UserNotifications

/// Sends a notification when a metric stays past its limit, with a cooldown per alert.
@MainActor final class AlertEngine: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = AlertEngine()
    nonisolated static let cleanAction = "CLEAN_MEMORY"
    nonisolated static let memoryCategory = "MEMORY_ALERT"

    enum Kind: String, CaseIterable { case cpu, memory, disk, battery, thermal }

    @Published private(set) var authorized: Bool?
    private var since: [Kind: Date] = [:]
    private var lastSent: [Kind: Date] = [:]
    private var lastLevel: [Kind: Double] = [:]
    private let sustain: TimeInterval = 30
    private let cooldown: TimeInterval = 15 * 60

    private var center: UNUserNotificationCenter? {
        // UserNotifications needs a real app bundle; `swift test` and `swift run` have none.
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
    }

    func configure() {
        center?.delegate = self
        updateActions()
        refreshAuthorization()
    }

    /// Called again when the language changes, so the button in the alert follows it.
    func updateActions() {
        let clean = UNNotificationAction(identifier: Self.cleanAction, title: Preferences.shared.t("Limpeza rápida", "Quick clean"))
        center?.setNotificationCategories([UNNotificationCategory(identifier: Self.memoryCategory, actions: [clean], intentIdentifiers: [])])
    }

    func refreshAuthorization() {
        center?.getNotificationSettings { settings in
            let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            Task { @MainActor in self.authorized = ok }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")") else { return }
        NSWorkspace.shared.open(url)
    }

    func requestPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in self.authorized = granted }
        }
    }

    func evaluate(_ s: Snapshot, usage: [AppUsage] = [], preferences p: Preferences) {
        guard p.alertsEnabled else { since = [:]; lastLevel = [:]; return }
        let now = Date()
        check(.cpu, s.cpuAvailable && s.cpu >= p.alertCPU, sustained: true, now: now) {
            let top = Self.culprit(usage, by: \.cpu, minimum: 0.3).map { p.t(" Quem mais usa: \($0).", " Using the most: \($0).") } ?? ""
            return (p.t("CPU elevado", "High CPU"), p.t("O processador está a \(Display.percent(s.cpu)) há mais de 30 segundos.", "The processor has been at \(Display.percent(s.cpu)) for over 30 seconds.") + top)
        }
        check(.memory, Self.memoryIsShort(pressure: s.pressure, fraction: s.memoryAvailable ? s.memoryFraction : 0, limit: p.alertMemory), sustained: true, now: now) {
            let top = Self.culprit(usage, by: \.memory, minimum: 0).map { p.t(" Quem mais usa: \($0).", " Using the most: \($0).") } ?? ""
            return (p.t("Pouca memória disponível", "Memory is running low"), p.t("O Mac está com dificuldade em arranjar memória (\(Display.percent(s.memoryFraction)) em uso).", "Your Mac is struggling to find memory (\(Display.percent(s.memoryFraction)) in use).") + top)
        }
        let disk = s.mainVolume
        let full = disk?.fraction ?? 0
        if full < p.alertDisk - 0.02 { lastLevel[.disk] = nil }
        check(.disk, full >= p.alertDisk, sustained: false, level: (full, 0.02), now: now) {
            (p.t("Disco quase cheio", "Disk almost full"), p.t("Restam \(Display.storage(disk?.free ?? 0)) em \(disk?.name ?? "disco").", "\(Display.storage(disk?.free ?? 0)) left on \(disk?.name ?? "disk")."))
        }
        let empty = 1 - (s.battery ?? 1)
        if s.onAC { lastLevel[.battery] = nil }
        check(.battery, (s.battery.map { $0 <= p.alertBattery } ?? false) && !s.onAC, sustained: false, level: (empty, 0.05), now: now) {
            (p.t("Bateria fraca", "Low battery"), p.t("Bateria a \(Display.percent(s.battery ?? 0)). Liga o carregador.", "Battery at \(Display.percent(s.battery ?? 0)). Connect the charger."))
        }
        check(.thermal, p.alertThermal && (s.thermal == .serious || s.thermal == .critical), sustained: false, now: now) {
            (p.t("Mac muito quente", "Mac running hot"), p.t("O macOS está a limitar o desempenho para arrefecer.", "macOS is limiting performance to cool down."))
        }
    }

    /// Pure decision used by `evaluate`, kept separate so it can be tested.
    nonisolated static func shouldFire(active: Bool, since: Date?, lastSent: Date?, now: Date, sustain: TimeInterval, cooldown: TimeInterval) -> Bool {
        guard active, let since else { return false }
        if now.timeIntervalSince(since) < sustain { return false }
        if let lastSent, now.timeIntervalSince(lastSent) < cooldown { return false }
        return true
    }

    /// A full disk can stay full for days, so it only alerts again after getting clearly worse.
    nonisolated static func gotWorse(level: Double, last: Double?, step: Double) -> Bool {
        guard let last else { return true }
        return level >= last + step - 0.0001
    }

    /// macOS's own pressure level decides; the percentage is only used when that is unavailable.
    nonisolated static func memoryIsShort(pressure: MemoryPressure?, fraction: Double, limit: Double) -> Bool {
        pressure.map { $0 != .normal } ?? (fraction >= limit)
    }

    nonisolated static func culprit(_ usage: [AppUsage], by key: KeyPath<AppUsage, Double>, minimum: Double) -> String? {
        usage.max { $0[keyPath: key] < $1[keyPath: key] }.flatMap { $0[keyPath: key] > minimum ? $0.name : nil }
    }

    private func check(_ kind: Kind, _ active: Bool, sustained: Bool, level: (value: Double, step: Double)? = nil, now: Date, message: () -> (String, String)) {
        if !active { since[kind] = nil; return }
        if since[kind] == nil { since[kind] = now }
        guard Self.shouldFire(active: true, since: since[kind], lastSent: lastSent[kind], now: now, sustain: sustained ? sustain : 0, cooldown: cooldown) else { return }
        if let level {
            guard Self.gotWorse(level: level.value, last: lastLevel[kind], step: level.step) else { return }
            lastLevel[kind] = level.value
        }
        lastSent[kind] = now
        let (title, body) = message()
        send(kind, title: title, body: body)
    }

    private func send(_ kind: Kind, title: String, body: String) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if kind == .memory { content.categoryIdentifier = Self.memoryCategory }
        center.add(UNNotificationRequest(identifier: "alert-\(kind.rawValue)", content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == Self.cleanAction { Task { @MainActor in MemoryCleaner.shared.clean() } }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
