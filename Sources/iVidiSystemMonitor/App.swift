import SwiftUI

/// Dock menu entry and global shortcut for quick memory cleaning.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var preferences: Preferences { Preferences.shared }
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Sampling starts at launch so the menu bar has values before any window opens.
        MainActor.assumeIsolated {
            Monitor.shared.start(preferences: .shared)
            AlertEngine.shared.configure()
            if !Preferences.shared.showInDock { AppPresence.shared.applyDockIcon(false) }
        }
        GlobalHotKey.shared.action = { Task { @MainActor in MemoryCleaner.shared.clean() } }
        GlobalHotKey.shared.setEnabled(UserDefaults.standard.object(forKey: "globalShortcut") as? Bool ?? true)
    }
    /// Closing the dashboard must not quit: the menu bar items keep running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let pt = preferences.language == "pt-PT"
        let menu = NSMenu()
        let item = NSMenuItem(title: pt ? "Limpeza rápida da memória" : "Quick memory clean", action: #selector(cleanFromDock), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        item.isEnabled = !MainActor.assumeIsolated { MemoryCleaner.shared.running }
        menu.addItem(item)
        return menu
    }
    @objc func cleanFromDock() { Task { @MainActor in MemoryCleaner.shared.clean() } }
}

@main
struct SystemMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var preferences = Preferences.shared
    @ObservedObject private var monitor = Monitor.shared
    @ObservedObject private var cleaner = MemoryCleaner.shared
    var body: some Scene {
        Window("iVidiSystemMonitor", id: "dashboard") {
            Dashboard().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .environment(\.locale, preferences.locale)
                .motionAware(preferences)
        }
        .defaultSize(width: 1080, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(preferences.t("Definições…", "Settings…")) { monitor.selected = .settings }
                    .keyboardShortcut(",")
            }
            CommandMenu(preferences.t("Memória", "Memory")) {
                Button(preferences.t("Limpeza rápida", "Quick clean")) { cleaner.clean() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(cleaner.running)
                Button(preferences.t("Limpeza profunda", "Deep clean")) { monitor.selected = .memory; DeepCleaner.shared.start() }
                    .keyboardShortcut("k", modifiers: [.command, .shift, .option])
                    .disabled(cleaner.running)
            }
        }
        // One menu bar item per metric, each with its own panel; turned on and off in Settings.
        // Declared right to left: the menu bar places later items further left.
        metricItem(.battery, isOn: preferences.menuBarBinding(\.showBattery, when: SystemInfo.hasBattery))
        metricItem(.network, isOn: preferences.menuBarBinding(\.showNetwork))
        metricItem(.disk, isOn: preferences.menuBarBinding(\.showDisk))
        metricItem(.memory, isOn: preferences.menuBarBinding(\.showMemory))
        metricItem(.gpu, isOn: preferences.menuBarBinding(\.showGPU, when: SystemInfo.hasGPU))
        metricItem(.cpu, isOn: preferences.menuBarBinding(\.showCPU))
        // Fallback so the app stays reachable when every metric is hidden.
        MenuBarExtra(isInserted: Binding(get: { !(preferences.showCPU || preferences.showMemory || preferences.showDisk || preferences.showNetwork || preferences.showGPU || preferences.showBattery) }, set: { _ in })) {
            MenuPanel().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .environment(\.locale, preferences.locale)
                .motionAware(preferences)
        } label: {
            Image(nsImage: MenuBarIcon.image(symbol: cleaner.running ? "sparkles" : "waveform.path.ecg", value: ""))
        }.menuBarExtraStyle(.window)
    }

    private func metricItem(_ metric: MenuMetric, isOn: Binding<Bool>) -> some Scene {
        MenuBarExtra(isInserted: isOn) {
            MetricPanel(metric: metric).environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .environment(\.locale, preferences.locale)
                .motionAware(preferences)
        } label: {
            if let lines = metric.menuBarLines(monitor.snapshot) {
                Image(nsImage: MenuBarIcon.image(lines: lines, reserve: metric.widestValue))
            } else {
                Image(nsImage: MenuBarIcon.image(symbol: metric == .memory && cleaner.running ? "sparkles" : metric.symbol, value: metric.value(monitor.snapshot), reserve: metric.widestValue))
            }
        }.menuBarExtraStyle(.window)
    }
}

struct MenuPanel: View {
    @ObservedObject private var deep = DeepCleaner.shared
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) var openWindow
    @Environment(\.motion) var motion
    @State private var pulse = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                BrandMark(size: 32); Text("iVidiSystemMonitor").font(.headline); Spacer()
                ZStack {
                    Circle().fill(m.paused ? .orange : .green).frame(width: 7, height: 7)
                    Circle().stroke(m.paused ? .orange : .green, lineWidth: 1.5).frame(width: 7, height: 7)
                        .scaleEffect(pulse && !m.paused ? 2.6 : 1).opacity(pulse && !m.paused ? 0 : 0.8)
                }
                .onAppear { if motion { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true } } }
            }
            HStack(spacing: 16) {
                CleanerOrb(fraction: m.snapshot.memoryFraction, size: 64)
                VStack(alignment: .leading, spacing: 8) {
                    Text(p.t("Memória", "Memory")).font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) { CleanButton(fullWidth: true); DeepCleanButton(fullWidth: true) }
                    CleanStatus()
                }
            }
            .padding(14)
            .background(violetAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(violetAccent.opacity(0.18)))
            if deep.visible { DeepCleanView(compact: true) }
            ForEach([Section.processor, .memory, .storage, .network, .battery]) { section in
                Button {
                    m.selected = section; openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Image(systemName: section.icon).frame(width: 22).foregroundStyle(.secondary)
                        Text(section.title(p)); Spacer()
                        Text(value(section)).monospacedDigit().foregroundStyle(.primary)
                            .contentTransition(.numericText()).animation(motion ? .easeInOut(duration: 0.35) : nil, value: value(section))
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(PressableStyle())
            }
            Divider()
            HStack {
                Button(p.t("Abrir painel", "Open dashboard")) { m.selected = .overview; openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) }
                Spacer()
                Button { m.selected = .settings; openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) } label: { Image(systemName: "gearshape") }.help(p.t("Definições", "Settings"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(p.t("Sair", "Quit"))
            }.buttonStyle(.borderless)
        }.padding(22).frame(width: 330)
    }
    func value(_ section: Section) -> String {
        let s = m.snapshot
        switch section {
        case .processor: return s.cpuAvailable ? Display.percent(s.cpu) : "…"
        case .memory: return s.memoryAvailable ? Display.bytes(s.memoryUsed) : "…"
        case .storage: return s.volumes.first.map { Display.percent($0.fraction) } ?? "…"
        case .network: return "↓ " + Display.rate(s.download)
        case .battery: return s.battery.map(Display.percent) ?? p.t("Corrente", "AC power")
        default: return ""
        }
    }
}
