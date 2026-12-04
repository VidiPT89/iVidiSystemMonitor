import SwiftUI
import Charts

struct Dashboard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @Environment(\.motion) var motion
    @Namespace private var navSelection
    @ObservedObject private var cleaner = MemoryCleaner.shared
    @ObservedObject private var deep = DeepCleaner.shared
    @State private var windowVisible = true
    private let mint = Color(red: 0.18, green: 0.76, blue: 0.62)
    private let violet = Color(red: 0.60, green: 0.48, blue: 0.93)
    private let blue = Color(red: 0.26, green: 0.60, blue: 0.94)
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            if windowVisible { content } else { Color(nsColor: .windowBackgroundColor) }
        }
        .background(WindowVisibilityReader(visible: $windowVisible))
        .frame(minWidth: 940, minHeight: 680)
        .tint(mint)
        .animation(motion ? .spring(response: 0.42, dampingFraction: 0.86) : nil, value: m.selected)
    }
    var content: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    Group {
                        if m.selected == .settings { settings }
                        else {
                            VStack(alignment: .leading, spacing: 26) {
                                if m.selected == .overview { overview }
                                if m.selected == .processor { processor }
                                if m.selected == .memory { memory }
                                if m.selected == .storage { storage }
                                if m.selected == .network { network }
                                if m.selected == .battery { battery }
                                if m.selected == .apps { AppsSection() }
                                footer
                            }
                        }
                    }
                    .id(m.selected)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                }.padding(32)
            }.background(Color(nsColor: .windowBackgroundColor))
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
            HStack(spacing: 12) {
                Image(systemName: item.icon).frame(width: 18).symbolEffect(.bounce, value: m.selected == item && motion)
                Text(item.title(p)).lineLimit(1).minimumScaleFactor(0.8); Spacer()
                if m.selected == item { Circle().fill(mint).frame(width: 5, height: 5).matchedGeometryEffect(id: "dot", in: navSelection) }
            }
                .font(.system(size: 13, weight: m.selected == item ? .semibold : .medium))
                .padding(.horizontal, 12).padding(.vertical, 12)
                .foregroundStyle(m.selected == item ? mint : .secondary)
                .background {
                    if m.selected == item { RoundedRectangle(cornerRadius: 10).fill(mint.opacity(0.12)).matchedGeometryEffect(id: "pill", in: navSelection) }
                }
                .contentShape(Rectangle())
        }.buttonStyle(PressableStyle())
    }
    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text(p.t("CADA DETALHE. EM TEMPO REAL.", "EVERY DETAIL. IN REAL TIME.")).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2).foregroundStyle(.secondary)
                Text(m.selected.title(p)).font(.system(size: 32, weight: .bold, design: .rounded))
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer()
            if m.selected != .settings {
                Button { m.paused.toggle() } label: {
                    Label(m.paused ? p.t("Em pausa", "Paused") : p.t("Em direto", "Live"), systemImage: m.paused ? "pause.circle.fill" : "dot.radiowaves.left.and.right")
                        // One pulse per new reading instead of an endless effect that redraws the window constantly.
                        .symbolEffect(.bounce, options: .nonRepeating, value: motion && !m.paused ? m.history.count : 0)
                        .contentTransition(.symbolEffect(.replace))
                        .font(.system(size: 11, weight: .semibold)).padding(10).background(mint.opacity(0.1), in: Capsule())
                }.buttonStyle(PressableStyle()).foregroundStyle(mint).help(p.t("Pausar ou retomar leituras", "Pause or resume readings"))
            }
        }
    }
    var subtitle: String {
        switch m.selected {
        case .overview: return p.t("Um olhar mais atento ao teu Mac.", "A closer look at your Mac.")
        case .processor: return p.t("Carga em cada núcleo, GPU e as apps mais exigentes.", "Load on every core, the GPU and the busiest apps.")
        case .memory: return p.t("Para onde vai a RAM e como a libertar.", "Where your RAM goes and how to free it.")
        case .storage: return p.t("Espaço nos discos e os ficheiros que mais ocupam.", "Disk space and the files taking the most room.")
        case .network: return p.t("Tráfego em tempo real e endereços.", "Live traffic and addresses.")
        case .battery: return p.t("Carga, saúde da bateria e temperatura.", "Charge, battery health and temperature.")
        case .apps: return p.t("CPU e memória de cada app, com histórico.", "CPU and memory for every app, with history.")
        case .settings: return p.t("Idioma, aparência, alertas e acesso web.", "Language, appearance, alerts and web access.")
        }
    }
    var overview: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                metric(p.t("PROCESSADOR", "PROCESSOR"), value: m.snapshot.cpuAvailable ? Display.percent(m.snapshot.cpu) : "…", detail: "\(m.snapshot.cores.count) " + p.t("núcleos", "cores"), icon: "cpu", color: mint, series: \.cpu, section: .processor)
                metric(p.t("MEMÓRIA", "MEMORY"), value: Display.bytes(m.snapshot.memoryUsed), detail: p.t("de ", "of ") + Display.bytes(m.snapshot.memoryTotal), icon: "memorychip", color: violet, series: \.memory, section: .memory)
            }.reveal(0)
            quickClean.reveal(1)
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
            }.reveal(2)
            HStack(spacing: 18) {
                mini("clock", p.t("TEMPO LIGADO", "UPTIME"), Display.duration(m.snapshot.uptime), mint)
                mini("battery.100percent", p.t("ENERGIA", "POWER"), m.snapshot.battery.map(Display.percent) ?? p.t("Corrente", "AC power"), .orange)
                mini("thermometer.medium", p.t("ESTADO TÉRMICO", "THERMAL STATE"), thermalTitle, blue)
            }.reveal(3)
        }
    }
    var quickClean: some View {
        card {
            HStack(spacing: 20) {
                CleanerOrb(fraction: m.snapshot.memoryFraction, size: 74)
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.t("ACESSO RÁPIDO", "QUICK ACTION")).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                    Text(p.t("Limpar cache de memória", "Clean memory cache")).font(.headline)
                    CleanStatus()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    CleanButton()
                    DeepCleanButton { m.selected = .memory }
                }
            }
        }
    }
    func metric(_ title: String, value: String, detail: String, icon symbol: String, color: Color, series: KeyPath<Sample, Double>, section: Section) -> some View {
        card {
            HStack { icon(symbol, color); Spacer(); arrow(section) }
            Text(title).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(value).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(motion ? .easeInOut(duration: 0.35) : nil, value: value)
                Spacer()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            graph(series, color: color, height: 48, percent: section != .network)
        }
    }
    func arrow(_ section: Section) -> some View {
        Button { m.selected = section } label: { Image(systemName: "arrow.up.right").foregroundStyle(.secondary) }.buttonStyle(PressableStyle()).help(section.title(p))
    }
    func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 17)).foregroundStyle(color).frame(width: 38, height: 38).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            .symbolEffect(.bounce, options: .nonRepeating, value: motion ? m.selected : .overview)
    }
    func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13, content: content).padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.06)))
            .hoverLift()
    }
    func mini(_ symbol: String, _ title: String, _ value: String, _ color: Color) -> some View {
        card { Image(systemName: symbol).foregroundStyle(color); Text(title).font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(.secondary); Text(value).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit() }
    }
    func graph(_ key: KeyPath<Sample, Double>, color: Color, height: CGFloat = 180, percent: Bool = true) -> some View {
        let values = m.history.map { $0[keyPath: key] }
        return Sparkline(values: values, maximum: percent ? 1 : max(1024, (values.max() ?? 0) * 1.15), color: color)
            .frame(height: height)
            .accessibilityLabel(p.t("Histórico dos últimos cinco minutos", "History over the last five minutes"))
    }
    var processor: some View {
        VStack(spacing: 18) {
            metric(p.t("UTILIZAÇÃO TOTAL", "TOTAL UTILIZATION"), value: Display.percent(m.snapshot.cpu), detail: m.reader.chip, icon: "cpu", color: mint, series: \.cpu, section: .processor).reveal(0)
            card {
                Text(p.t("Por núcleo", "Per core")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 18) {
                    ForEach(Array(m.snapshot.cores.enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 9) { Text("\(index + 1)").foregroundStyle(.secondary); ProgressView(value: value).tint(mint).animation(motion ? .easeInOut(duration: 0.4) : nil, value: value); Text(Display.percent(value)).monospacedDigit().contentTransition(.numericText()).animation(motion ? .easeInOut : nil, value: value) }.font(.caption).padding(10)
                            .reveal(index)
                    }
                }
            }.reveal(1)
            GPUCard().reveal(2)
            TopAppsCard(sort: .cpu).reveal(3)
        }
    }
    var memory: some View {
        VStack(spacing: 18) {
            metric(p.t("MEMÓRIA EM UTILIZAÇÃO", "MEMORY IN USE"), value: Display.bytes(m.snapshot.memoryUsed), detail: Display.bytes(m.snapshot.memoryTotal) + " RAM", icon: "memorychip", color: violet, series: \.memory, section: .memory).reveal(0)
            HStack(spacing: 18) {
                mini("lock", p.t("RESERVADA", "WIRED"), Display.bytes(m.snapshot.memoryWired), violet)
                mini("archivebox", p.t("COMPRIMIDA", "COMPRESSED"), Display.bytes(m.snapshot.memoryCompressed), violet)
                mini("arrow.left.arrow.right", "SWAP", Display.bytes(m.snapshot.swapUsed), .orange)
            }.reveal(1)
            MemoryBreakdown().reveal(1)
            card {
                HStack(spacing: 24) {
                    CleanerOrb(fraction: m.snapshot.memoryFraction, size: 120)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(p.t("Dar espaço ao essencial", "Make room for what matters")).font(.headline)
                        Text(p.t("Rápida: liberta a cache em segundos. Profunda: grava dados pendentes, liberta a cache e mostra as apps que mais ocupam RAM.", "Quick: releases the cache in seconds. Deep: writes pending data, releases the cache and shows the apps using the most RAM.")).foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) { CleanButton(); DeepCleanButton() }
                        CleanStatus()
                    }
                    Spacer()
                }
                Text(AppEnvironment.sandboxed ? p.t("Liberta cache e comprime memória parada para dar espaço livre. Não fecha apps nem garante um ganho de desempenho.", "Releases cache and compresses idle memory to make free room. It does not quit apps or guarantee a performance improvement.") : (cleaner.passwordless ? "" : p.t("O macOS pede autorização de administrador (podes desligar isto nas Definições). ", "macOS asks for administrator authorization (you can turn this off in Settings). ")) + p.t("Esta ação liberta cache de ficheiros, não a memória das aplicações abertas, e não garante um ganho de desempenho. O acesso a ficheiros pode ficar temporariamente mais lento.", "This releases file cache, not memory used by running apps, and does not guarantee a performance improvement. File access may be temporarily slower.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Label(p.t("Também na barra de menus, no Dock e com ", "Also in the menu bar, the Dock and with ") + GlobalHotKey.label, systemImage: "bolt.fill").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(p.t("Abrir Monitor de Atividade", "Open Activity Monitor")) { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }.buttonStyle(.link)
                }
            }.reveal(2)
            if deep.visible {
                card { DeepCleanView() }
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
            TopAppsCard(sort: .memory).reveal(3)
        }
    }
    var storage: some View {
        VStack(spacing: 18) {
            if m.snapshot.volumes.isEmpty { Text(p.t("Sem volumes disponíveis.", "No volumes available.")) }
            ForEach(Array(m.snapshot.volumes.enumerated()), id: \.element.id) { index, disk in
                card {
                    HStack { icon(disk.ejectable ? "externaldrive" : "internaldrive", .orange); Text(disk.name).font(.headline); if disk.ejectable { EjectButton(volume: disk) }; Spacer(); Text(Display.percent(disk.fraction)).font(.title2).monospacedDigit() }
                    ProgressView(value: disk.fraction).tint(.orange)
                    HStack { Text(Display.bytes(disk.used) + p.t(" utilizados", " used")); Spacer(); Text(Display.bytes(disk.free) + p.t(" disponíveis", " available")) }.font(.caption).foregroundStyle(.secondary)
                    Text(p.t("Capacidade: ", "Capacity: ") + Display.bytes(disk.total)).font(.caption).foregroundStyle(.secondary)
                }.reveal(index)
            }
            Text(p.t("Volumes APFS podem partilhar espaço livre. As capacidades não devem ser somadas.", "APFS volumes may share free space. Their capacities should not be added together.")).font(.caption).foregroundStyle(.secondary)
            LargeFilesCard().reveal(2)
        }
    }
    var network: some View {
        VStack(spacing: 18) {
            card { Text("DOWNLOAD").font(.caption).foregroundStyle(.secondary); Text(Display.rate(m.snapshot.download)).font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit(); graph(\.download, color: blue, percent: false) }.reveal(0)
            card { Text("UPLOAD").font(.caption).foregroundStyle(.secondary); Text(Display.rate(m.snapshot.upload)).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit(); graph(\.upload, color: violet, height: 90, percent: false) }.reveal(1)
            Text(p.t("Interfaces físicas: ", "Physical interfaces: ") + (m.snapshot.interfaces.isEmpty ? p.t("nenhuma ativa", "none active") : m.snapshot.interfaces.joined(separator: ", "))).font(.caption).foregroundStyle(.secondary)
            Text(p.t("Tráfego da rede local e da Internet. Não é um teste da velocidade contratada.", "Local network and Internet traffic. This is not a broadband speed test.")).font(.caption).foregroundStyle(.secondary)
            AddressesCard().reveal(2)
        }
    }
    var thermalTitle: String {
        switch m.snapshot.thermal { case .nominal: return p.t("Normal", "Normal"); case .fair: return p.t("Moderado", "Moderate"); case .serious: return p.t("Elevado", "High"); case .critical: return p.t("Crítico", "Critical"); @unknown default: return "?" }
    }
    var battery: some View {
        VStack(spacing: 18) { batteryNow; BatteryHealthCard().reveal(1) }
    }
    var batteryNow: some View {
        card {
            icon("battery.100percent", mint)
            Text(m.snapshot.battery.map(Display.percent) ?? p.t("Alimentação externa", "External power")).font(.system(size: 54, weight: .semibold, design: .rounded)).monospacedDigit()
            if let level = m.snapshot.battery { ProgressView(value: level).tint(mint) }
            Text(m.snapshot.charging ? p.t("A carregar", "Charging") : m.snapshot.onAC ? p.t("Ligado à corrente", "Connected to power") : p.t("A utilizar bateria", "Running on battery")).foregroundStyle(.secondary)
            if let time = m.snapshot.batteryTime { Text(p.t("Estimativa: ", "Estimate: ") + "\(time) min").font(.caption) }
            Divider()
            LabeledContent(p.t("Estado térmico", "Thermal state"), value: thermalTitle)
            LabeledContent(p.t("Tempo ligado", "Uptime"), value: Display.duration(m.snapshot.uptime))
        }.reveal(0)
    }
    var settings: some View {
        VStack(spacing: 18) {
            card {
                Text(p.t("À tua maneira", "Make it yours")).font(.headline)
                Picker(p.t("Idioma", "Language"), selection: $p.language) { Text("Português (Portugal)").tag("pt-PT"); Text("English").tag("en") }.pickerStyle(.menu)
                Picker(p.t("Aparência", "Appearance"), selection: $p.appearance) { Text(p.t("Sistema", "System")).tag("system"); Text(p.t("Claro", "Light")).tag("light"); Text(p.t("Escuro", "Dark")).tag("dark") }.pickerStyle(.segmented)
                Toggle(p.t("Reduzir movimento", "Reduce motion"), isOn: $p.reduceMotion)
            }.reveal(0)
            StartupCard().reveal(0)
            card {
                Text(p.t("Limpeza de memória", "Memory cleanup")).font(.headline)
                Toggle(p.t("Pedir confirmação nos botões", "Ask for confirmation on buttons"), isOn: $p.confirmBeforeCleaning)
                Toggle(p.t("Atalho global ", "Global shortcut ") + GlobalHotKey.label, isOn: $p.globalShortcut)
                if !AppEnvironment.sandboxed {
                    Divider()
                    HStack {
                        Toggle(p.t("Limpar sem pedir password", "Clean without asking for a password"), isOn: Binding(get: { cleaner.passwordless }, set: { cleaner.setPasswordless($0) }))
                            .disabled(cleaner.configuring)
                        if cleaner.configuring { ProgressView().controlSize(.small) }
                    }
                    Text(p.t("Pede a password uma única vez para criar uma regra do sistema que permite à tua conta executar apenas o comando /usr/sbin/purge sem password. Desligar remove a regra (também pede a password).", "Asks for your password once to add a system rule that lets your account run only the /usr/sbin/purge command without a password. Turning it off removes the rule (also asks for the password).")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(p.t("Nunca pede password: a app reserva memória por instantes para o macOS libertar cache e comprimir memória parada, e devolve-a logo. Demora um ou dois segundos e nunca usa mais de metade da RAM.", "Never asks for a password: the app briefly reserves memory so macOS releases cache and compresses idle memory, then hands it straight back. It takes a second or two and never uses more than half of the RAM.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.reveal(1)
            card {
                Text(p.t("Barra de menus e atualização", "Menu bar and refresh")).font(.headline)
                Toggle(p.t("Mostrar CPU", "Show CPU"), isOn: $p.showCPU)
                Toggle(p.t("Mostrar memória", "Show memory"), isOn: $p.showMemory)
                Toggle(p.t("Mostrar disco", "Show disk"), isOn: $p.showDisk)
                Toggle(p.t("Mostrar download", "Show download"), isOn: $p.showNetwork)
                Toggle(p.t("Mostrar GPU", "Show GPU"), isOn: $p.showGPU)
                Toggle(p.t("Mostrar bateria", "Show battery"), isOn: $p.showBattery)
                Picker(p.t("Atualizar a cada", "Refresh every"), selection: $p.interval) { Text("1 s").tag(1.0); Text("2 s").tag(2.0); Text("5 s").tag(5.0) }
            }.reveal(2)
            AlertsSettingsCard().reveal(3)
            WebAccessCard().reveal(3)
            ExportCard().reveal(3)
            card {
                HStack { BrandMark(size: 60); VStack(alignment: .leading, spacing: 5) { Text("iVidiSystemMonitor").font(.headline); Text(p.t("Versão ", "Version ") + AppPresence.version).font(.caption).foregroundStyle(.secondary) } }
                Text("Developed by David Arsénio Martins").font(.system(size: 13, weight: .medium))
                HStack(spacing: 20) { Link("ividi.dev ↗", destination: URL(string: "https://ividi.dev/")!); Link("GitHub ↗", destination: URL(string: "https://github.com/VidiPT89/")!) }.font(.caption)
                Text(p.t("Os dados ficam no teu Mac. Sem contas, sem recolha de dados.", "Your data stays on your Mac. No accounts, no data collection.")).font(.caption).foregroundStyle(.secondary)
            }.reveal(3)
        }.toggleStyle(.switch)
    }
    var footer: some View {
        HStack { Image(systemName: "lock.shield"); Text(p.t("Só no teu Mac", "Only on your Mac")); Spacer(); Text(p.t("Histórico de 5 min · ", "5 min history · ") + "\(Int(p.interval)) s") }.font(.system(size: 10)).foregroundStyle(.tertiary)
    }
}

struct BrandMark: View {
    var size: CGFloat
    private static var brandURL: URL? {
        #if SWIFT_PACKAGE
        return Bundle.module.url(forResource: "BrandIcon", withExtension: "png")
        #else
        return Bundle.main.url(forResource: "BrandIcon", withExtension: "png")
        #endif
    }
    private static let image: NSImage = brandURL
        .flatMap(NSImage.init(contentsOf:)) ?? NSApplication.shared.applicationIconImage
    var body: some View {
        Image(nsImage: Self.image)
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("iVidiSystemMonitor")
    }
}
