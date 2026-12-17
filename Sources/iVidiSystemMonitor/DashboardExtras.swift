import SwiftUI
import Charts

let mintAccent = Color(red: 0.18, green: 0.76, blue: 0.62)
let blueAccent = Color(red: 0.26, green: 0.60, blue: 0.94)

/// Same look as the dashboard cards.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 13) { content }
            .padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.06)))
            .hoverLift()
    }
}

struct CardTitle: View {
    let text: String
    let symbol: String
    var color: Color = mintAccent
    var body: some View {
        Label(text, systemImage: symbol).font(.headline).foregroundStyle(.primary)
            .labelStyle(TintedIcon(color: color))
    }
}

private struct TintedIcon: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) { configuration.icon.foregroundStyle(color); configuration.title }
    }
}

struct InfoRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit().textSelection(.enabled) }.font(.system(size: 13))
    }
}

// MARK: - Memory

struct MemoryBreakdown: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        let s = m.snapshot
        let parts: [(String, Double, Color)] = [
            (p.t("Apps", "Apps"), s.memoryApp, violetAccent),
            (p.t("Reservada", "Wired"), s.memoryWired, pinkAccent),
            (p.t("Comprimida", "Compressed"), s.memoryCompressed, .orange),
            (p.t("Cache", "Cache"), s.memoryCached, blueAccent),
            (p.t("Livre", "Free"), s.memoryFree, mintAccent),
        ]
        Card {
            CardTitle(text: p.t("Distribuição da memória", "Memory breakdown"), symbol: "chart.bar.doc.horizontal", color: violetAccent)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.0) { part in
                        RoundedRectangle(cornerRadius: 4).fill(part.2.gradient)
                            .frame(width: max(2, geo.size.width * part.1 / max(1, s.memoryTotal)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 14)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading, spacing: 10) {
                ForEach(parts, id: \.0) { part in
                    HStack(spacing: 8) {
                        Circle().fill(part.2).frame(width: 8, height: 8)
                        Text(part.0).foregroundStyle(.secondary)
                        Text(Display.bytes(part.1)).monospacedDigit()
                    }.font(.system(size: 12))
                }
            }
            Text(p.t("A cache guarda ficheiros recentes na RAM e é libertada automaticamente quando as apps precisam.", "Cache keeps recent files in RAM and is released automatically when apps need it.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Processor

struct GPUCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: "GPU", symbol: "cube.transparent", color: pinkAccent)
            if let gpu = m.snapshot.gpu {
                HStack(alignment: .firstTextBaseline) {
                    Text(Display.percent(gpu.utilization)).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    Spacer()
                    Text(gpu.name).font(.caption).foregroundStyle(.secondary)
                }
                Sparkline(values: m.history.map(\.gpu), maximum: 1, color: pinkAccent).frame(height: 60)
                InfoRow(title: p.t("Memória gráfica em uso", "Graphics memory in use"), value: Display.bytes(gpu.memoryInUse))
            } else {
                Text(p.t("Informação da GPU indisponível.", "GPU information unavailable.")).foregroundStyle(.secondary)
            }
        }
    }
}

struct TopAppsCard: View {
    enum Sort { case cpu, memory }
    let sort: Sort
    var limit = 6
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        let list = Array(m.apps.sorted { sort == .cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }.prefix(limit))
        let top = max(sort == .cpu ? (list.first?.cpu ?? 1) : (list.first?.memory ?? 1), 0.0001)
        Card {
            CardTitle(text: sort == .cpu ? p.t("Apps que mais usam o processador", "Apps using the most CPU") : p.t("Apps que mais usam memória", "Apps using the most memory"), symbol: "square.stack.3d.up", color: sort == .cpu ? mintAccent : violetAccent)
            if list.isEmpty { Text(p.t("A recolher dados…", "Collecting data…")).foregroundStyle(.secondary) }
            ForEach(list) { app in
                HStack(spacing: 10) {
                    AppIcon(pid: app.pid, size: 20)
                    Text(app.name).lineLimit(1)
                    Spacer()
                    Capsule().fill((sort == .cpu ? mintAccent : violetAccent).opacity(0.75))
                        .frame(width: max(4, 90 * (sort == .cpu ? app.cpu : app.memory) / top), height: 5)
                    Text(sort == .cpu ? Display.percent(app.cpu) : Display.bytes(app.memory)).monospacedDigit().foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
                }
                .font(.system(size: 13))
            }
            if sort == .cpu { Text(p.t("100% equivale a um núcleo completo.", "100% equals one full core.")).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct AppIcon: View {
    let pid: pid_t
    let size: CGFloat
    var body: some View {
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: "app").frame(width: size, height: size)
        }
    }
}

// MARK: - Apps section

struct AppsSection: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @State private var sortByMemory = false
    @State private var selected: String?

    var body: some View {
        let list = m.apps.sorted { sortByMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }
        VStack(spacing: 18) {
            if let id = selected ?? list.first?.id, let app = m.apps.first(where: { $0.id == id }) {
                Card {
                    HStack(spacing: 12) {
                        AppIcon(pid: app.pid, size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name).font(.headline)
                            Text(p.t("Histórico dos últimos 5 minutos", "Last 5 minutes")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("CPU " + Display.percent(app.cpu)).monospacedDigit()
                            Text(Display.bytes(app.memory)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    let history = m.appHistory[app.id] ?? []
                    Chart(history, id: \.date) { s in
                        LineMark(x: .value("t", s.date), y: .value("CPU", s.cpu), series: .value("m", "CPU")).foregroundStyle(mintAccent).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis(.hidden).chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in AxisValueLabel { if let d = v.as(Double.self) { Text(Display.percent(d)) } } } }
                    .frame(height: 110)
                    Chart(history, id: \.date) { s in
                        AreaMark(x: .value("t", s.date), y: .value("Mem", s.memory)).foregroundStyle(LinearGradient(colors: [violetAccent.opacity(0.35), violetAccent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("t", s.date), y: .value("Mem", s.memory)).foregroundStyle(violetAccent).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis(.hidden).chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in AxisValueLabel { if let d = v.as(Double.self) { Text(Display.bytes(d)) } } } }
                    .frame(height: 90)
                }
                .reveal(0)
            }
            Card {
                HStack {
                    CardTitle(text: p.t("Aplicações abertas", "Open apps"), symbol: "square.stack.3d.up")
                    Spacer()
                    Picker("", selection: $sortByMemory) { Text("CPU").tag(false); Text(p.t("Memória", "Memory")).tag(true) }.pickerStyle(.segmented).frame(width: 180)
                    Button { CSVExporter.save(CSVExporter.apps(list), name: "iVidiSystemMonitor-apps.csv") } label: { Image(systemName: "square.and.arrow.up") }.help(p.t("Exportar CSV", "Export CSV")).accessibilityLabel(p.t("Exportar CSV", "Export CSV"))
                }
                ForEach(list) { app in
                    Button { selected = app.id } label: {
                        HStack(spacing: 10) {
                            AppIcon(pid: app.pid, size: 22)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text(Display.percent(app.cpu)).monospacedDigit().frame(width: 64, alignment: .trailing)
                            Text(Display.bytes(app.memory)).monospacedDigit().foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
                        }
                        .font(.system(size: 13)).padding(.vertical, 6).padding(.horizontal, 8)
                        .background((selected ?? list.first?.id) == app.id ? mintAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }.buttonStyle(PressableStyle())
                }
            }
            .reveal(1)
            if !m.background.isEmpty { BackgroundCard().reveal(2) }
        }
    }
}

// MARK: - Storage

struct EjectButton: View {
    let volume: Volume
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @State private var failed = false
    @State private var ejecting = false
    var body: some View {
        HStack(spacing: 8) {
            Button(action: eject) { Label(ejecting ? p.t("A ejetar…", "Ejecting…") : p.t("Ejetar", "Eject"), systemImage: "eject.fill") }
                .buttonStyle(.bordered).controlSize(.small).disabled(ejecting)
                .help(p.t("Ejetar disco", "Eject disk"))
            if failed { Text(p.t("Não foi possível ejetar: o disco está em uso.", "Could not eject: the disk is in use.")).font(.caption).foregroundStyle(.orange) }
        }
    }
    /// Off the main thread: a slow disk can take several seconds to finish writing.
    private func eject() {
        ejecting = true; failed = false
        let url = URL(fileURLWithPath: volume.path)
        Task {
            let done = await Task.detached { (try? NSWorkspace.shared.unmountAndEjectDevice(at: url)) != nil }.value
            ejecting = false; failed = !done
            if done { m.forceDiskRefresh() }
        }
    }
}

struct LargeFilesCard: View {
    @EnvironmentObject var p: Preferences
    @ObservedObject var scanner = LargeFileScanner.shared
    @State private var pendingTrash: LargeFile?
    var body: some View {
        Card {
            HStack {
                CardTitle(text: p.t("Ficheiros grandes", "Large files"), symbol: "doc.text.magnifyingglass", color: .orange)
                Spacer()
                Picker("", selection: $p.largeFileMinimum) {
                    Text("> 100 MB").tag(100_000_000.0); Text("> 500 MB").tag(500_000_000.0); Text("> 1 GB").tag(1_000_000_000.0); Text("> 5 GB").tag(5_000_000_000.0)
                }.frame(width: 120)
                if scanner.scanning {
                    Button(p.t("Parar", "Stop")) { scanner.cancel() }
                } else {
                    Button {
                        if AppEnvironment.sandboxed { scanner.chooseAndScan(minimum: p.largeFileMinimum, prompt: p.t("Procurar", "Scan")) } else { scanner.scan(minimum: p.largeFileMinimum) }
                    } label: { Label(AppEnvironment.sandboxed ? p.t("Escolher pasta…", "Choose folder…") : p.t("Procurar", "Scan"), systemImage: "magnifyingglass") }.buttonStyle(.borderedProminent).tint(.orange)
                }
            }
            Text(AppEnvironment.sandboxed
                 ? p.t("Escolhe a pasta onde procurar (por exemplo, a tua pasta pessoal). Apagar move o ficheiro para o Lixo.", "Choose the folder to search (for example, your home folder). Deleting moves the file to the Trash.")
                 : p.t("Procura na tua pasta pessoal (sem a Biblioteca). Apagar move o ficheiro para o Lixo.", "Searches your home folder (Library excluded). Deleting moves the file to the Trash.")).font(.caption).foregroundStyle(.secondary)
            if scanner.scanning {
                HStack { ProgressView().controlSize(.small); Text(p.t("\(scanner.scanned) itens analisados…", "\(scanner.scanned) items scanned…")).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
            } else if scanner.finished && scanner.files.isEmpty {
                Text(p.t("Nenhum ficheiro acima deste tamanho.", "No files above this size.")).font(.caption).foregroundStyle(.secondary)
            }
            if let name = scanner.trashFailed {
                Label(p.t("Não foi possível mover \(name) para o Lixo.", "Could not move \(name) to the Trash."), systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            ForEach(Array(scanner.files.prefix(30).enumerated()), id: \.element.id) { index, file in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.url.lastPathComponent).lineLimit(1)
                        Text(file.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(Display.storage(file.size)).monospacedDigit().foregroundStyle(.secondary)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless).help(p.t("Mostrar no Finder", "Show in Finder")).accessibilityLabel(p.t("Mostrar no Finder", "Show in Finder"))
                    Button { pendingTrash = file } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(.red).help(p.t("Mover para o Lixo", "Move to Trash")).accessibilityLabel(p.t("Mover para o Lixo", "Move to Trash"))
                }
                .font(.system(size: 13))
                .reveal(min(index, 10))
            }
        }
        .confirmationDialog(p.t("Mover para o Lixo?", "Move to Trash?"), isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }), titleVisibility: .visible, presenting: pendingTrash) { file in
            Button(p.t("Mover para o Lixo", "Move to Trash"), role: .destructive) { scanner.trash(file) }
            Button(p.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { file in
            Text(file.url.lastPathComponent + " · " + Display.storage(file.size))
        }
    }
}

// MARK: - Network

struct AddressesCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: p.t("Endereços", "Addresses"), symbol: "point.3.connected.trianglepath.dotted", color: blueAccent)
            if m.addresses.local.isEmpty { InfoRow(title: p.t("IP local", "Local IP"), value: p.t("sem ligação", "not connected")) }
            ForEach(m.addresses.local, id: \.address) { item in InfoRow(title: p.t("IP local", "Local IP") + " (\(item.name))", value: item.address) }
            InfoRow(title: p.t("Gateway", "Gateway"), value: m.addresses.gateway ?? (m.addresses.routeInterface.map { $0.hasPrefix("utun") ? "VPN (\($0))" : $0 } ?? "—"))
            HStack {
                Text(p.t("IP público", "Public IP")).foregroundStyle(.secondary)
                Spacer()
                if let ip = m.publicIP { Text(ip).monospacedDigit().textSelection(.enabled) }
                if m.publicIPFailed { Text(p.t("sem resposta", "no response")).foregroundStyle(.orange) }
                Button(m.fetchingPublicIP ? p.t("A obter…", "Fetching…") : (m.publicIP == nil ? p.t("Mostrar", "Show") : p.t("Atualizar", "Refresh"))) { m.fetchPublicIP() }
                    .buttonStyle(.link).disabled(m.fetchingPublicIP)
            }.font(.system(size: 13))
            Text(p.t("O IP público só é pedido quando carregas em Mostrar (serviço api.ipify.org).", "The public IP is only requested when you press Show (api.ipify.org service).")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Battery

struct BatteryHealthCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: p.t("Saúde da bateria", "Battery health"), symbol: "heart.text.square", color: mintAccent)
            if let b = m.batteryHealth {
                if let health = b.health {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Display.percent(health)).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(p.t("da capacidade original", "of original capacity")).foregroundStyle(.secondary)
                    }
                    ProgressView(value: health).tint(health > 0.8 ? mintAccent : .orange)
                }
                if let cycles = b.cycles { InfoRow(title: p.t("Ciclos de carga", "Charge cycles"), value: "\(cycles)") }
                if let full = b.fullCapacity, let design = b.designCapacity { InfoRow(title: p.t("Capacidade", "Capacity"), value: "\(full) / \(design) mAh") }
                if let t = b.temperature { InfoRow(title: p.t("Temperatura", "Temperature"), value: Display.temperature(t)) }
            } else {
                Text(p.t("Este Mac não tem bateria.", "This Mac has no battery.")).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Settings

struct AlertsSettingsCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @ObservedObject var alerts = AlertEngine.shared
    var body: some View {
        Card {
            CardTitle(text: p.t("Alertas e notificações", "Alerts and notifications"), symbol: "bell.badge", color: .orange)
            Toggle(p.t("Ativar alertas", "Enable alerts"), isOn: $p.alertsEnabled)
                .onChange(of: p.alertsEnabled) { _, on in if on { alerts.requestPermission() } }
            if p.alertsEnabled {
                if alerts.authorized == false {
                    Label(p.t("As notificações estão desativadas para o iVidiSystemMonitor nas Definições do Sistema.", "Notifications are turned off for iVidiSystemMonitor in System Settings."), systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    Button(p.t("Abrir Definições do Sistema", "Open System Settings")) { alerts.openSystemSettings() }.buttonStyle(.link).font(.caption)
                }
                slider(p.t("CPU acima de", "CPU above"), $p.alertCPU, 0.5...1)
                if m.snapshot.pressure == nil { slider(p.t("Memória acima de", "Memory above"), $p.alertMemory, 0.5...1) }
                slider(p.t("Disco acima de", "Disk above"), $p.alertDisk, 0.5...0.99)
                slider(p.t("Bateria abaixo de", "Battery below"), $p.alertBattery, 0.05...0.5)
                Toggle(p.t("Avisar quando o Mac aquecer", "Warn when the Mac runs hot"), isOn: $p.alertThermal)
                Text(p.t("O CPU avisa ao fim de 30 segundos acima do limite. A memória avisa quando o próprio macOS diz que está com falta dela, e esse alerta tem um botão de limpeza rápida. Cada alerta repete no máximo a cada 15 minutos; os de disco e bateria só repetem se a situação piorar.", "CPU alerts after 30 seconds above the limit. Memory alerts when macOS itself reports a shortage, and that alert has a quick clean button. Each alert repeats at most every 15 minutes; disk and battery alerts repeat only if things get worse.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { alerts.refreshAuthorization() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in alerts.refreshAuthorization() }
    }
    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack { Text(title).frame(width: 150, alignment: .leading); Slider(value: value, in: range, step: 0.05); Text(Display.percent(value.wrappedValue)).monospacedDigit().frame(width: 44, alignment: .trailing) }.font(.system(size: 13))
    }
}

struct WebAccessCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    @State private var copied = false
    @ObservedObject private var web = WebStatus.shared
    var body: some View {
        Card {
            CardTitle(text: p.t("Acesso web e API", "Web access and API"), symbol: "globe", color: blueAccent)
            Toggle(p.t("Ativar painel web e REST API", "Enable web dashboard and REST API"), isOn: $p.webEnabled)
            if p.webEnabled {
                Toggle(p.t("Permitir outros dispositivos na rede local", "Allow other devices on the local network"), isOn: $p.webLAN)
                HStack {
                    Text(p.t("Porta", "Port")).foregroundStyle(.secondary)
                    TextField("8089", value: $p.webPort, format: .number.grouping(.never)).frame(width: 80).textFieldStyle(.roundedBorder)
                    Spacer()
                }.font(.system(size: 13))
                HStack {
                    Text(p.t("Chave", "Passkey")).foregroundStyle(.secondary)
                    Text(p.webKey).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).lineLimit(1)
                    Spacer()
                    Button(copied ? p.t("Copiada", "Copied") : p.t("Copiar", "Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.webKey, forType: .string); copied = true }.buttonStyle(.link)
                    Button(p.t("Nova chave", "New key")) { p.regenerateWebKey(); copied = false }.buttonStyle(.link)
                }.font(.system(size: 13))
                if case .failed(let reason) = web.status {
                    Label(message(reason), systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
                if p.webLAN {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.t("IPs autorizados (vazio = qualquer IP da rede, separados por vírgulas)", "Allowed IPs (empty = any IP on the network, comma separated)")).font(.caption).foregroundStyle(.secondary)
                        TextField("192.168.1.20, 192.168.1.21", text: $p.webAllowedIPs).textFieldStyle(.roundedBorder)
                    }
                }
                let host = p.webLAN ? (m.addresses.local.first?.address ?? "localhost") : "localhost"
                let url = "http://\(host):\(p.webPort)/"
                HStack {
                    Link(url, destination: URL(string: url) ?? URL(string: "http://localhost")!).font(.system(size: 13, design: .monospaced))
                    Spacer()
                }
                Text(p.t("API: GET /api/metrics e /api/apps com o cabeçalho X-API-Key. Só leitura; a ligação é HTTP sem cifra, por isso usa apenas em redes de confiança.", "API: GET /api/metrics and /api/apps with the X-API-Key header. Read-only; the connection is unencrypted HTTP, so use it only on trusted networks.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func message(_ reason: String) -> String {
        switch reason {
        case "port": return p.t("Porta inválida: usa um número entre 1024 e 65535.", "Invalid port: use a number between 1024 and 65535.")
        case "busy": return p.t("A porta está a ser usada por outra app. Escolhe outra.", "Another app is using this port. Choose a different one.")
        default: return p.t("Não foi possível iniciar o servidor. Tenta outra porta.", "The server could not start. Try another port.")
        }
    }
}

struct ExportCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: p.t("Exportar dados", "Export data"), symbol: "square.and.arrow.up", color: violetAccent)
            Text(p.t("Exporta os últimos 5 minutos de CPU, memória, GPU e rede, ou a utilização atual por app.", "Exports the last 5 minutes of CPU, memory, GPU and network, or current usage per app.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button { CSVExporter.save(CSVExporter.history(m.history), name: "iVidiSystemMonitor-history.csv") } label: { Label(p.t("Histórico (CSV)", "History (CSV)"), systemImage: "chart.xyaxis.line") }
                Button { CSVExporter.save(CSVExporter.apps(m.apps), name: "iVidiSystemMonitor-apps.csv") } label: { Label(p.t("Apps (CSV)", "Apps (CSV)"), systemImage: "square.stack.3d.up") }
            }
        }
    }
}

struct StartupCard: View {
    @EnvironmentObject var p: Preferences
    @ObservedObject var presence = AppPresence.shared
    var body: some View {
        Card {
            CardTitle(text: p.t("Arranque e Dock", "Startup and Dock"), symbol: "power.circle", color: mintAccent)
            Toggle(p.t("Abrir ao iniciar sessão", "Open at login"), isOn: Binding(get: { presence.launchAtLogin || presence.needsApproval }, set: { presence.setLaunchAtLogin($0) }))
            if presence.needsApproval {
                HStack {
                    Label(p.t("Falta autorizar nas Definições do Sistema.", "Needs approval in System Settings."), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button(p.t("Abrir", "Open")) { presence.openLoginItemsSettings() }.buttonStyle(.link)
                }.font(.caption)
            }
            if presence.loginError {
                // macOS refuses a new entry while one from another folder exists, and the app cannot remove that one.
                HStack(alignment: .firstTextBaseline) {
                    Text(p.t("Não foi possível alterar. Confirma que a app está na pasta Aplicações. Se já aparecer nos Itens de Início de Sessão, remove-a de lá e tenta de novo.", "Could not change this. Check that the app is in the Applications folder. If it is already listed in Login Items, remove it there and try again.")).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Button(p.t("Abrir", "Open")) { presence.openLoginItemsSettings() }.buttonStyle(.link)
                }.font(.caption)
            }
            Toggle(p.t("Mostrar ícone no Dock", "Show icon in the Dock"), isOn: $p.showInDock)
            Text(p.t("Sem ícone no Dock, a app fica só na barra de menus; o painel abre a partir dos ícones no topo do ecrã.", "Without a Dock icon the app lives in the menu bar; open the dashboard from the icons at the top of the screen.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { presence.refresh() }
    }
}
