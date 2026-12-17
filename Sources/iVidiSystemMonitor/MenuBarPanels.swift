import SwiftUI

/// One menu bar item per metric, each with its own panel.
enum MenuMetric: CaseIterable {
    case cpu, gpu, memory, disk, network, battery
    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network: return "arrow.down.circle"
        case .gpu: return "cube.transparent"
        case .battery: return "battery.75percent"
        }
    }
    var section: Section {
        switch self {
        case .cpu: return .processor
        case .memory: return .memory
        case .disk: return .storage
        case .network: return .network
        case .gpu: return .processor
        case .battery: return .battery
        }
    }
    var color: Color {
        switch self {
        case .cpu, .battery: return mintAccent
        case .memory: return violetAccent
        case .disk: return .orange
        case .network: return blueAccent
        case .gpu: return pinkAccent
        }
    }
    @MainActor func value(_ s: Snapshot) -> String {
        switch self {
        case .cpu: return s.cpuAvailable ? Display.percent(s.cpu) : "…"
        case .memory: return s.memoryAvailable ? Display.percent(s.memoryFraction) : "…"
        case .disk: return s.mainVolume.map { Display.percent($0.fraction) } ?? "…"
        case .network: return Display.rate(s.download)
        case .gpu: return s.gpu.map { Display.percent($0.utilization) } ?? "…"
        case .battery: return s.battery.map(Display.percent) ?? "AC"
        }
    }
    /// Metrics with two readings show them stacked in one item: upload above, download below.
    @MainActor func menuBarLines(_ s: Snapshot) -> [(symbol: String, value: String)]? {
        switch self {
        case .network: return [("arrow.up", Display.rate(s.upload)), ("arrow.down", Display.rate(s.download))]
        default: return nil
        }
    }
    /// Read by VoiceOver before the value.
    @MainActor func name(_ p: Preferences) -> String { self == .cpu ? "CPU" : self == .gpu ? "GPU" : section.title(p) }
    /// The widest text this metric can show, so its menu bar item keeps one width
    /// and does not push the items beside it when the number grows ("5%" to "100%").
    var widestValue: String {
        switch self {
        case .network: return Display.number(888.8, digits: 1) + " MB/s"
        default: return "100%"
        }
    }
}

enum MenuBarIcon {
    /// The menu bar keeps only one image per item, so icon and value are drawn into one template image.
    @MainActor private static var cache: [String: NSImage] = [:]

    /// Cached by symbol and text: the scene body runs on every update, but a label only needs
    /// drawing when its text changes.
    /// `reserve` is the widest value the item can show: the label always takes its width,
    /// with the value aligned to the right, so the item never changes size.
    @MainActor static func image(symbol: String, value: String, reserve: String = "", name: String = "iVidiSystemMonitor") -> NSImage {
        let key = [name, symbol, value, reserve].joined(separator: "|")
        if let hit = cache[key] { return hit }
        if cache.count > 400 { cache.removeAll() }
        let image = render(symbol: symbol, value: value, reserve: reserve, name: name)
        cache[key] = image
        return image
    }

    /// Every item uses the same typeface and weight; only the stacked network item is smaller.
    private static let weight: Font.Weight = .medium
    private static func valueFont(size: CGFloat) -> Font { .system(size: size, weight: weight).monospacedDigit() }

    /// Two readings stacked in one item, each right-aligned in the width of `reserve`.
    @MainActor static func image(lines: [(symbol: String, value: String)], reserve: String, name: String = "") -> NSImage {
        let key = name + "|" + lines.map { $0.symbol + "|" + $0.value }.joined(separator: "||") + "|" + reserve
        if let hit = cache[key] { return hit }
        if cache.count > 400 { cache.removeAll() }
        let label = VStack(alignment: .trailing, spacing: -1) {
            ForEach(lines.indices, id: \.self) { index in
                HStack(spacing: 2) {
                    Image(systemName: lines[index].symbol).font(.system(size: 7, weight: weight))
                    ZStack(alignment: .trailing) {
                        Text(reserve).hidden()
                        Text(lines[index].value)
                    }
                }
            }
        }
        .font(valueFont(size: 9))
        .foregroundStyle(.black)
        .frame(height: 22)
        let image = finish(label, fallback: lines.first?.symbol ?? "network", description: name + " " + zip(["↑", "↓"], lines).map { $0 + " " + $1.value }.joined(separator: ", "))
        cache[key] = image
        return image
    }

    @MainActor private static func finish(_ label: some View, fallback: String, description: String) -> NSImage {
        let renderer = ImageRenderer(content: label)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    @MainActor private static func render(symbol: String, value: String, reserve: String, name: String) -> NSImage {
        // A tight gap keeps every item narrow, so all of them fit in the menu bar.
        let label = HStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 11, weight: weight))
            if !value.isEmpty {
                ZStack(alignment: .trailing) {
                    Text(reserve).hidden()
                    Text(value)
                }
                .font(valueFont(size: 12))
            }
        }
        .foregroundStyle(.black)
        .frame(height: 18)
        return finish(label, fallback: symbol, description: value.isEmpty ? name : name + " " + value)
    }
}

struct MetricPanel: View {
    let metric: MenuMetric
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var deep = DeepCleaner.shared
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
                Text(metric == .gpu ? "GPU" : metric.section.title(p).uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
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
                        if let pressure = s.pressure { row(p.t("Pressão", "Pressure"), pressure.title(p)) }
                        row(p.t("Reservada", "Wired"), Display.bytes(s.memoryWired))
                        row(p.t("Comprimida", "Compressed"), Display.bytes(s.memoryCompressed))
                        row("Swap", Display.bytes(s.swapUsed))
                    }
                }
                HStack(spacing: 8) {
                    CleanButton(fullWidth: true)
                    // Runs right here in the menu bar panel; it does not open the dashboard.
                    DeepCleanButton(fullWidth: true)
                }
                CleanStatus()
                if deep.visible {
                    Divider()
                    DeepCleanView(compact: true)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        case .disk:
            VStack(alignment: .leading, spacing: 12) {
                if s.volumes.isEmpty { Text(p.t("A ler volumes…", "Reading volumes…")).foregroundStyle(.secondary) }
                ForEach(s.volumes) { disk in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(disk.name).font(.subheadline.weight(.semibold)); Spacer(); Text(Display.percent(disk.fraction)).monospacedDigit() }
                        ProgressView(value: disk.fraction).tint(metric.color)
                        Text(Display.storage(disk.free) + p.t(" disponíveis de ", " available of ") + Display.storage(disk.total)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                row(p.t("Leitura", "Read"), Display.storage(s.diskRead) + "/s")
                row(p.t("Escrita", "Write"), Display.storage(s.diskWrite) + "/s")
            }
        case .network:
            VStack(alignment: .leading, spacing: 12) {
                chart(\.download, percent: false)
                row("↓ Download", Display.rate(s.download))
                row("↑ Upload", Display.rate(s.upload))
                row(p.t("Interfaces", "Interfaces"), s.interfaces.isEmpty ? p.t("nenhuma ativa", "none active") : s.interfaces.joined(separator: ", "))
                if let ip = m.addresses.local.first { row(p.t("IP local", "Local IP"), ip.address) }
            }
        case .gpu:
            VStack(alignment: .leading, spacing: 12) {
                chart(\.gpu, percent: true)
                if let gpu = s.gpu {
                    row(p.t("Modelo", "Model"), gpu.name)
                    row(p.t("Memória gráfica", "Graphics memory"), Display.bytes(gpu.memoryInUse))
                }
            }
        case .battery:
            VStack(alignment: .leading, spacing: 8) {
                if let level = s.battery { ProgressView(value: level).tint(metric.color) }
                row(p.t("Estado", "State"), s.charging ? p.t("A carregar", "Charging") : s.onAC ? p.t("Ligado à corrente", "On power") : p.t("Bateria", "Battery"))
                if let time = s.batteryTime { row(p.t("Estimativa", "Estimate"), Display.minutes(time)) }
                if let h = m.batteryHealth {
                    if let health = h.health { row(p.t("Saúde", "Health"), Display.percent(health)) }
                    if let cycles = h.cycles { row(p.t("Ciclos", "Cycles"), "\(cycles)") }
                    if let t = h.temperature { row(p.t("Temperatura", "Temperature"), Display.temperature(t)) }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(p.t("Abrir painel", "Open dashboard")) { open(metric.section) }
            Spacer()
            Button { open(.settings) } label: { Image(systemName: "gearshape") }.help(p.t("Definições", "Settings")).accessibilityLabel(p.t("Definições", "Settings"))
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(p.t("Sair", "Quit")).accessibilityLabel(p.t("Sair", "Quit"))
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
        let values = m.history.map { $0[keyPath: key] }
        return Sparkline(values: values, maximum: percent ? 1 : max(1024, (values.max() ?? 0) * 1.15), color: metric.color).frame(height: 70)
    }
}
