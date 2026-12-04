import SwiftUI
import Charts

struct Dashboard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.accessibilityReduceMotion) var systemReduceMotion
    @StateObject private var cleaner = MemoryCleaner()
    @State private var confirmClean = false
    private let mint = Color(red: 0.18, green: 0.76, blue: 0.62)
    private let violet = Color(red: 0.60, green: 0.48, blue: 0.93)
    private let blue = Color(red: 0.26, green: 0.60, blue: 0.94)
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if m.selected == .settings { settings }
                    else {
                        if m.selected == .overview { overview }
                        if m.selected == .processor { processor }
                        if m.selected == .memory { memory }
                        if m.selected == .storage { storage }
                        if m.selected == .network { network }
                        if m.selected == .battery { battery }
                        footer
                    }
                }.padding(32)
            }.background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 940, minHeight: 680)
        .tint(mint)
        .animation(p.reduceMotion || systemReduceMotion ? nil : .easeInOut(duration: 0.22), value: m.selected)
        .confirmationDialog(p.t("Limpar a cache de memória?", "Clear memory cache?"), isPresented: $confirmClean, titleVisibility: .visible) {
            Button(p.t("Limpar cache", "Clear cache")) { cleaner.clean() }
            Button(p.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(p.t("O macOS vai pedir autorização de administrador. Esta ação liberta cache de ficheiros, não a memória das aplicações abertas. O acesso a ficheiros pode ficar temporariamente mais lento.", "macOS will ask for administrator authorization. This releases file cache, not memory used by running apps. File access may be temporarily slower."))
        }
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 10) {
                BrandMark(size: 48)
                VStack(alignment: .leading, spacing: 3) { Text("iSystem").font(.system(size: 20, weight: .bold)); Text("MONITOR").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(3).foregroundStyle(.secondary) }
            }.padding(.top, 28).padding(.bottom, 15)
            Text(p.t("O TEU MAC", "YOUR MAC")).font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(.secondary)
            VStack(spacing: 7) {
                ForEach(Section.allCases.filter { $0 != .settings }) { item in nav(item) }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 7) {
                Image(systemName: "laptopcomputer").font(.title2).foregroundStyle(mint)
                Text(m.reader.chip).font(.system(size: 12, weight: .semibold))
                Text("\(Display.bytes(m.snapshot.memoryTotal)) RAM · macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(mint.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            nav(.settings)
        }.padding(20).frame(width: 230).background(.ultraThinMaterial)
    }
    func nav(_ item: Section) -> some View {
        Button { m.selected = item } label: {
            HStack(spacing: 12) { Image(systemName: item.icon).frame(width: 18); Text(item.title(p)).lineLimit(1).minimumScaleFactor(0.8); Spacer(); if m.selected == item { Circle().fill(mint).frame(width: 5, height: 5) } }
                .font(.system(size: 13, weight: m.selected == item ? .semibold : .medium))
                .padding(.horizontal, 12).padding(.vertical, 12)
                .foregroundStyle(m.selected == item ? mint : .secondary)
                .background(m.selected == item ? mint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text(p.t("CADA DETALHE. EM TEMPO REAL.", "EVERY DETAIL. IN REAL TIME.")).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2).foregroundStyle(.secondary)
                Text(m.selected.title(p)).font(.system(size: 32, weight: .bold, design: .rounded))
                Text(p.t("Um olhar mais atento ao teu Mac.", "A closer look at your Mac.")).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer()
            if m.selected != .settings {
                Button { m.paused.toggle() } label: {
                    Label(m.paused ? p.t("Em pausa", "Paused") : p.t("Em direto", "Live"), systemImage: m.paused ? "pause.circle.fill" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold)).padding(10).background(mint.opacity(0.1), in: Capsule())
                }.buttonStyle(.plain).foregroundStyle(mint).help(p.t("Pausar ou retomar leituras", "Pause or resume readings"))
            }
        }
    }
    var overview: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                metric(p.t("PROCESSADOR", "PROCESSOR"), value: m.snapshot.cpuAvailable ? Display.percent(m.snapshot.cpu) : "…", detail: "\(m.snapshot.cores.count) " + p.t("núcleos", "cores"), icon: "cpu", color: mint, series: \.cpu, section: .processor)
                metric(p.t("MEMÓRIA", "MEMORY"), value: Display.bytes(m.snapshot.memoryUsed), detail: p.t("de ", "of ") + Display.bytes(m.snapshot.memoryTotal), icon: "memorychip", color: violet, series: \.memory, section: .memory)
            }
            HStack(spacing: 18) {
                metric(p.t("REDE · DOWNLOAD", "NETWORK · DOWNLOAD"), value: Display.rate(m.snapshot.download), detail: "↑ " + Display.rate(m.snapshot.upload), icon: "network", color: blue, series: \.download, section: .network)
                card {
                    HStack { icon("internaldrive", .orange); Spacer(); arrow(.storage) }
                    Text(p.t("ARMAZENAMENTO", "STORAGE")).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                    if let disk = m.snapshot.volumes.first {
                        Text(Display.bytes(disk.free)).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(p.t("disponíveis em ", "available on ") + disk.name).font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: disk.fraction).tint(.orange).padding(.top, 25)
                    } else { Text(p.t("A ler volumes…", "Reading volumes…")) }
                }
            }
            HStack(spacing: 18) {
                mini("clock", p.t("TEMPO LIGADO", "UPTIME"), Display.duration(m.snapshot.uptime), mint)
                mini("battery.100percent", p.t("ENERGIA", "POWER"), m.snapshot.battery.map(Display.percent) ?? p.t("Corrente", "AC power"), .orange)
                mini("thermometer.medium", p.t("ESTADO TÉRMICO", "THERMAL STATE"), thermalTitle, blue)
            }
        }
    }
    func metric(_ title: String, value: String, detail: String, icon symbol: String, color: Color, series: KeyPath<Sample, Double>, section: Section) -> some View {
        card {
            HStack { icon(symbol, color); Spacer(); arrow(section) }
            Text(title).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(value).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(p.reduceMotion || systemReduceMotion ? nil : .easeInOut(duration: 0.35), value: value)
                Spacer()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            graph(series, color: color, height: 48, percent: section != .network)
        }
    }
    func arrow(_ section: Section) -> some View {
        Button { m.selected = section } label: { Image(systemName: "arrow.up.right").foregroundStyle(.secondary) }.buttonStyle(.plain).help(section.title(p))
    }
    func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 17)).foregroundStyle(color).frame(width: 38, height: 38).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
    }
    func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13, content: content).padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.06)))
    }
    func mini(_ symbol: String, _ title: String, _ value: String, _ color: Color) -> some View {
        card { Image(systemName: symbol).foregroundStyle(color); Text(title).font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(.secondary); Text(value).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit() }
    }
    func graph(_ key: KeyPath<Sample, Double>, color: Color, height: CGFloat = 180, percent: Bool = true) -> some View {
        Chart(m.history) { sample in
            AreaMark(x: .value("Time", sample.date), y: .value("Value", sample[keyPath: key])).foregroundStyle(LinearGradient(colors: [color.opacity(0.25), color.opacity(0.01)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.linear)
            LineMark(x: .value("Time", sample.date), y: .value("Value", sample[keyPath: key])).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.linear)
        }.chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: 0...(percent ? 1 : max(1024, (m.history.map { $0[keyPath: key] }.max() ?? 0) * 1.15)))
            .frame(height: height).accessibilityLabel(p.t("Histórico dos últimos cinco minutos", "History over the last five minutes"))
    }
    var processor: some View {
        VStack(spacing: 18) {
            metric(p.t("UTILIZAÇÃO TOTAL", "TOTAL UTILIZATION"), value: Display.percent(m.snapshot.cpu), detail: m.reader.chip, icon: "cpu", color: mint, series: \.cpu, section: .processor)
            card {
                Text(p.t("Por núcleo", "Per core")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 18) {
                    ForEach(Array(m.snapshot.cores.enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 9) { Text("\(index + 1)").foregroundStyle(.secondary); ProgressView(value: value).tint(mint); Text(Display.percent(value)).monospacedDigit() }.font(.caption).padding(10)
                    }
                }
            }
        }
    }
    var memory: some View {
        VStack(spacing: 18) {
            metric(p.t("MEMÓRIA EM UTILIZAÇÃO", "MEMORY IN USE"), value: Display.bytes(m.snapshot.memoryUsed), detail: Display.bytes(m.snapshot.memoryTotal) + " RAM", icon: "memorychip", color: violet, series: \.memory, section: .memory)
            HStack(spacing: 18) {
                mini("lock", p.t("RESERVADA", "WIRED"), Display.bytes(m.snapshot.memoryWired), violet)
                mini("archivebox", p.t("COMPRIMIDA", "COMPRESSED"), Display.bytes(m.snapshot.memoryCompressed), violet)
                mini("arrow.left.arrow.right", "SWAP", Display.bytes(m.snapshot.swapUsed), .orange)
            }
            card {
                HStack {
                    icon("sparkles", violet)
                    VStack(alignment: .leading, spacing: 5) { Text(p.t("Dar espaço ao essencial", "Make room for what matters")).font(.headline); Text(p.t("Limpeza manual da cache de memória", "Manual memory cache cleanup")).foregroundStyle(.secondary).font(.caption) }
                    Spacer()
                    if cleaner.running { ProgressView().controlSize(.small) }
                    Button(p.t("Limpar memória", "Clean memory")) { confirmClean = true }.buttonStyle(.borderedProminent).tint(violet).disabled(cleaner.running)
                }
                Text(p.t("O macOS gere a RAM automaticamente. Limpar a cache não fecha aplicações nem garante um ganho de desempenho. Usa esta opção apenas quando precisares.", "macOS manages RAM automatically. Clearing cache does not close apps or guarantee a performance improvement. Use this option only when needed.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let outcome = cleaner.outcome {
                    Text(outcome == .success ? p.t("Cache limpa. As leituras seguintes mostram o estado atual do sistema.", "Cache cleared. Subsequent readings show the current system state.") : outcome == .cancelled ? p.t("Limpeza cancelada.", "Cleanup cancelled.") : p.t("Não foi possível limpar a cache. Confirma a autorização de administrador.", "Could not clear the cache. Check administrator authorization.")).font(.caption).foregroundStyle(outcome == .failed ? .orange : violet)
                }
                Button(p.t("Abrir Monitor de Atividade", "Open Activity Monitor")) { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }.buttonStyle(.link)
            }
        }
    }
    var storage: some View {
        VStack(spacing: 18) {
            if m.snapshot.volumes.isEmpty { Text(p.t("Sem volumes disponíveis.", "No volumes available.")) }
            ForEach(m.snapshot.volumes) { disk in
                card {
                    HStack { icon("internaldrive", .orange); Text(disk.name).font(.headline); Spacer(); Text(Display.percent(disk.fraction)).font(.title2).monospacedDigit() }
                    ProgressView(value: disk.fraction).tint(.orange)
                    HStack { Text(Display.bytes(disk.used) + p.t(" utilizados", " used")); Spacer(); Text(Display.bytes(disk.free) + p.t(" disponíveis", " available")) }.font(.caption).foregroundStyle(.secondary)
                    Text(p.t("Capacidade: ", "Capacity: ") + Display.bytes(disk.total)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(p.t("Volumes APFS podem partilhar espaço livre. As capacidades não devem ser somadas.", "APFS volumes may share free space. Their capacities should not be added together.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    var network: some View {
        VStack(spacing: 18) {
            card { Text("DOWNLOAD").font(.caption).foregroundStyle(.secondary); Text(Display.rate(m.snapshot.download)).font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit(); graph(\.download, color: blue, percent: false) }
            card { Text("UPLOAD").font(.caption).foregroundStyle(.secondary); Text(Display.rate(m.snapshot.upload)).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit(); graph(\.upload, color: violet, height: 90, percent: false) }
            Text(p.t("Interfaces físicas: ", "Physical interfaces: ") + (m.snapshot.interfaces.isEmpty ? p.t("nenhuma ativa", "none active") : m.snapshot.interfaces.joined(separator: ", "))).font(.caption).foregroundStyle(.secondary)
            Text(p.t("Tráfego da rede local e da Internet. Não é um teste da velocidade contratada.", "Local network and Internet traffic. This is not a broadband speed test.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    var thermalTitle: String {
        switch m.snapshot.thermal { case .nominal: return p.t("Normal", "Normal"); case .fair: return p.t("Moderado", "Moderate"); case .serious: return p.t("Elevado", "High"); case .critical: return p.t("Crítico", "Critical"); @unknown default: return "?" }
    }
    var battery: some View {
        card {
            icon("battery.100percent", mint)
            Text(m.snapshot.battery.map(Display.percent) ?? p.t("Alimentação externa", "External power")).font(.system(size: 54, weight: .semibold, design: .rounded)).monospacedDigit()
            if let level = m.snapshot.battery { ProgressView(value: level).tint(mint) }
            Text(m.snapshot.charging ? p.t("A carregar", "Charging") : m.snapshot.onAC ? p.t("Ligado à corrente", "Connected to power") : p.t("A utilizar bateria", "Running on battery")).foregroundStyle(.secondary)
            if let time = m.snapshot.batteryTime { Text(p.t("Estimativa: ", "Estimate: ") + "\(time) min").font(.caption) }
            Divider()
            LabeledContent(p.t("Estado térmico", "Thermal state"), value: thermalTitle)
            LabeledContent(p.t("Tempo ligado", "Uptime"), value: Display.duration(m.snapshot.uptime))
        }
    }
    var settings: some View {
        VStack(spacing: 18) {
            card {
                Text(p.t("À tua maneira", "Make it yours")).font(.headline)
                Picker(p.t("Idioma", "Language"), selection: $p.language) { Text("Português (Portugal)").tag("pt-PT"); Text("English").tag("en") }.pickerStyle(.menu)
                Picker(p.t("Aparência", "Appearance"), selection: $p.appearance) { Text(p.t("Sistema", "System")).tag("system"); Text(p.t("Claro", "Light")).tag("light"); Text(p.t("Escuro", "Dark")).tag("dark") }.pickerStyle(.segmented)
                Toggle(p.t("Reduzir movimento", "Reduce motion"), isOn: $p.reduceMotion)
            }
            card {
                Text(p.t("Barra de menus e atualização", "Menu bar and refresh")).font(.headline)
                Toggle(p.t("Mostrar CPU", "Show CPU"), isOn: $p.showCPU)
                Toggle(p.t("Mostrar memória", "Show memory"), isOn: $p.showMemory)
                Toggle(p.t("Mostrar disco", "Show disk"), isOn: $p.showDisk)
                Toggle(p.t("Mostrar download", "Show download"), isOn: $p.showNetwork)
                Picker(p.t("Atualizar a cada", "Refresh every"), selection: $p.interval) { Text("1 s").tag(1.0); Text("2 s").tag(2.0); Text("5 s").tag(5.0) }
            }
            card {
                HStack { BrandMark(size: 60); VStack(alignment: .leading, spacing: 5) { Text("iSystemMonitor").font(.headline); Text("1.0.0").font(.caption).foregroundStyle(.secondary) } }
                Text("Developed by David Arsénio Martins").font(.system(size: 13, weight: .medium))
                HStack(spacing: 20) { Link("ividi.dev ↗", destination: URL(string: "https://ividi.dev/")!); Link("GitHub ↗", destination: URL(string: "https://github.com/VidiPT89/")!) }.font(.caption)
                Text(p.t("Os dados ficam no teu Mac. Sem contas, sem recolha de dados.", "Your data stays on your Mac. No accounts, no data collection.")).font(.caption).foregroundStyle(.secondary)
            }
        }.toggleStyle(.switch)
    }
    var footer: some View {
        HStack { Image(systemName: "lock.shield"); Text(p.t("Só no teu Mac", "Only on your Mac")); Spacer(); Text(p.t("Histórico de 5 min · ", "5 min history · ") + "\(Int(p.interval)) s") }.font(.system(size: 10)).foregroundStyle(.tertiary)
    }
}

struct BrandMark: View {
    var size: CGFloat
    private static let image: NSImage = Bundle.module.url(forResource: "BrandIcon", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApplication.shared.applicationIconImage
    var body: some View {
        Image(nsImage: Self.image)
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("iSystemMonitor")
    }
}
