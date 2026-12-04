import SwiftUI

/// Dock menu entry and global shortcut for quick memory cleaning.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var preferences: Preferences?
    func applicationDidFinishLaunching(_ notification: Notification) {
        GlobalHotKey.shared.action = { Task { @MainActor in MemoryCleaner.shared.clean() } }
        GlobalHotKey.shared.setEnabled(UserDefaults.standard.object(forKey: "globalShortcut") as? Bool ?? true)
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let pt = preferences?.language == "pt-PT"
        let menu = NSMenu()
        let item = NSMenuItem(title: pt ? "Limpar cache de memória" : "Clean memory cache", action: #selector(cleanFromDock), keyEquivalent: "")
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
    @StateObject private var preferences = Preferences()
    @StateObject private var monitor = Monitor()
    @ObservedObject private var cleaner = MemoryCleaner.shared
    var body: some Scene {
        Window("iSystemMonitor", id: "dashboard") {
            Dashboard().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .motionAware(preferences)
                .task { delegate.preferences = preferences; monitor.start(preferences: preferences) }
        }
        .defaultSize(width: 1080, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(preferences.t("Definições…", "Settings…")) { monitor.selected = .settings }
                    .keyboardShortcut(",")
            }
            CommandMenu(preferences.t("Memória", "Memory")) {
                Button(preferences.t("Limpar cache de memória", "Clean memory cache")) { cleaner.clean() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(cleaner.running)
            }
        }
        MenuBarExtra {
            MenuPanel().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .motionAware(preferences)
                .task { delegate.preferences = preferences; monitor.start(preferences: preferences) }
        } label: {
            // The menu bar keeps only one image and one text, so the whole label is drawn into one template image.
            Image(nsImage: menuBarImage)
        }.menuBarExtraStyle(.window)
    }

    @MainActor private var menuBarImage: NSImage {
        let s = monitor.snapshot
        var items: [(String, String)] = []
        if cleaner.running { items.append(("sparkles", "")) }
        if preferences.showCPU { items.append(("cpu", Display.percent(s.cpu))) }
        if preferences.showMemory { items.append(("memorychip", Display.percent(s.memoryFraction))) }
        if preferences.showDisk, let disk = s.volumes.first { items.append(("internaldrive", Display.percent(disk.fraction))) }
        if preferences.showNetwork { items.append(("arrow.down.circle", Display.rate(s.download))) }
        if items.isEmpty { items.append(("waveform.path.ecg", "")) }
        let label = HStack(spacing: 10) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 3) {
                    Image(systemName: item.0).font(.system(size: 12, weight: .medium))
                    if !item.1.isEmpty { Text(item.1).font(.system(size: 12, weight: .medium)).monospacedDigit() }
                }
            }
        }
        .foregroundStyle(.black)
        .frame(height: 18)
        let renderer = ImageRenderer(content: label)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: nil)!
        image.isTemplate = true
        image.accessibilityDescription = "iSystemMonitor"
        return image
    }
}

struct MenuPanel: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) var openWindow
    @Environment(\.motion) var motion
    @State private var pulse = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                BrandMark(size: 32); Text("iSystemMonitor").font(.headline); Spacer()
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
                    CleanButton(fullWidth: true)
                    CleanStatus()
                }
            }
            .padding(14)
            .background(violetAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(violetAccent.opacity(0.18)))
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
