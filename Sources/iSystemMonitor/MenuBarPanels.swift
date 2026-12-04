import SwiftUI
import Charts

/// One menu bar item per metric, each with its own panel.
enum MenuMetric: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network: return "arrow.down.circle"
        }
    }
    var section: Section {
        switch self {
        case .cpu: return .processor
        case .memory: return .memory
        case .disk: return .storage
        case .network: return .network
        }
    }
    var color: Color {
        switch self {
        case .cpu: return Color(red: 0.18, green: 0.76, blue: 0.62)
        case .memory: return violetAccent
        case .disk: return .orange
        case .network: return Color(red: 0.26, green: 0.60, blue: 0.94)
        }
    }
    @MainActor func value(_ s: Snapshot) -> String {
        switch self {
        case .cpu: return s.cpuAvailable ? Display.percent(s.cpu) : "…"
        case .memory: return s.memoryAvailable ? Display.percent(s.memoryFraction) : "…"
        case .disk: return s.volumes.first.map { Display.percent($0.fraction) } ?? "…"
        case .network: return Display.rate(s.download)
        }
    }
}

enum MenuBarIcon {
    /// The menu bar keeps only one image per item, so icon and value are drawn into one template image.
    @MainActor static func image(symbol: String, value: String) -> NSImage {
        let label = HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
            if !value.isEmpty { Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit() }
        }
        .foregroundStyle(.black)
        .frame(height: 18)
        let renderer = ImageRenderer(content: label)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        image.accessibilityDescription = value.isEmpty ? "iSystemMonitor" : value
        return image
    }
}

struct MetricPanel: View {
    let metric: MenuMetric
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) private var openWindow
    @Environment(\.motion) private var motion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            content.reveal(1)
            Divider()
            footer
        }
        .padding(20)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: metric.symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(metric.color)
                .frame(width: 40, height: 40).background(metric.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .symbolEffect(.bounce, options: .nonRepeating, value: motion)
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.section.title(p).uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                Text(metric.value(m.snapshot)).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText()).animation(motion ? .easeInOut(duration: 0.35) : nil, value: metric.value(m.snapshot))
            }
            Spacer()
        }.reveal(0)
    }

    @ViewBuilder private var content: some View {
        let s = m.snapshot
        switch metric {
        case .cpu:
            VStack(alignment: .leading, spacing: 12) {
                chart(\.cpu, percent: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(Array(s.cores.enumerated()), id: \.offset) { _, value in
                        GeometryReader { geo in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3).fill(metric.color.opacity(0.12))
                                RoundedRectangle(cornerRadius: 3).fill(metric.color).frame(height: max(2, geo.size.height * value))
                            }
                        }
                        .frame(height: 34)
                        .animation(motion ? .easeInOut(duration: 0.4) : nil, value: value)
                    }
                }
                row(p.t("Núcleos", "Cores"), "\(s.cores.count)")
                row(p.t("Tempo ligado", "Uptime"), Display.duration(s.uptime))
            }
        case .memory:
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    CleanerOrb(fraction: s.memoryFraction, size: 72)
                    VStack(alignment: .leading, spacing: 6) {
                        row(p.t("Em uso", "In use"), Display.bytes(s.memoryUsed))
                        row(p.t("Reservada", "Wired"), Display.bytes(s.memoryWired))
                        row(p.t("Comprimida", "Compressed"), Display.bytes(s.memoryCompressed))
                        row("Swap", Display.bytes(s.swapUsed))
                    }
                }
                HStack(spacing: 8) {
                    CleanButton(fullWidth: true)
                    DeepCleanButton(fullWidth: true) { open(.memory) }
                }
                CleanStatus()
            }
        case .disk:
            VStack(alignment: .leading, spacing: 12) {
                if s.volumes.isEmpty { Text(p.t("A ler volumes…", "Reading volumes…")).foregroundStyle(.secondary) }
                ForEach(s.volumes) { disk in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(disk.name).font(.subheadline.weight(.semibold)); Spacer(); Text(Display.percent(disk.fraction)).monospacedDigit() }
                        ProgressView(value: disk.fraction).tint(metric.color)
                        Text(Display.bytes(disk.free) + p.t(" disponíveis de ", " available of ") + Display.bytes(disk.total)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        case .network:
            VStack(alignment: .leading, spacing: 12) {
                chart(\.download, percent: false)
                row("↓ Download", Display.rate(s.download))
                row("↑ Upload", Display.rate(s.upload))
                row(p.t("Interfaces", "Interfaces"), s.interfaces.isEmpty ? p.t("nenhuma ativa", "none active") : s.interfaces.joined(separator: ", "))
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(p.t("Abrir painel", "Open dashboard")) { open(metric.section) }
            Spacer()
            Button { open(.settings) } label: { Image(systemName: "gearshape") }.help(p.t("Definições", "Settings"))
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(p.t("Sair", "Quit"))
        }.buttonStyle(.borderless)
    }

    private func open(_ section: Section) {
        m.selected = section
        openWindow(id: "dashboard")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit().lineLimit(1) }.font(.system(size: 12))
    }

    private func chart(_ key: KeyPath<Sample, Double>, percent: Bool) -> some View {
        Chart(m.history) { sample in
            AreaMark(x: .value("Time", sample.date), y: .value("Value", sample[keyPath: key]))
                .foregroundStyle(LinearGradient(colors: [metric.color.opacity(0.3), metric.color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Time", sample.date), y: .value("Value", sample[keyPath: key])).foregroundStyle(metric.color).lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartYScale(domain: 0...(percent ? 1 : max(1024, (m.history.map { $0[keyPath: key] }.max() ?? 0) * 1.15)))
        .frame(height: 70)
    }
}
