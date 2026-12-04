import SwiftUI

@main
struct SystemMonitorApp: App {
    @StateObject private var preferences = Preferences()
    @StateObject private var monitor = Monitor()
    var body: some Scene {
        Window("iSystemMonitor", id: "dashboard") {
            Dashboard().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .task { monitor.start(preferences: preferences) }
        }
        .defaultSize(width: 1080, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(preferences.t("Definições…", "Settings…")) { monitor.selected = .settings }
                    .keyboardShortcut(",")
            }
        }
        MenuBarExtra {
            MenuPanel().environmentObject(preferences).environmentObject(monitor)
                .preferredColorScheme(preferences.scheme)
                .task { monitor.start(preferences: preferences) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                if preferences.showCPU { Text("C \(Display.percent(monitor.snapshot.cpu))") }
                if preferences.showMemory { Text("M \(Display.percent(monitor.snapshot.memoryFraction))") }
                if preferences.showDisk, let disk = monitor.snapshot.volumes.first { Text("D \(Display.percent(disk.fraction))") }
                if preferences.showNetwork { Text("↓\(Display.rate(monitor.snapshot.download))") }
            }.monospacedDigit()
        }.menuBarExtraStyle(.window)
    }
}

struct MenuPanel: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Image(systemName: "waveform.path.ecg").foregroundStyle(.mint); Text("iSystemMonitor").font(.headline); Spacer(); Circle().fill(m.paused ? .orange : .green).frame(width: 7, height: 7) }
            ForEach([Section.processor, .memory, .storage, .network, .battery]) { section in
                Button {
                    m.selected = section; openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Image(systemName: section.icon).frame(width: 22).foregroundStyle(.secondary)
                        Text(section.title(p)); Spacer()
                        Text(value(section)).monospacedDigit().foregroundStyle(.primary)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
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
