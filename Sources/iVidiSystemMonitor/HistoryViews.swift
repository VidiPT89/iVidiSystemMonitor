import SwiftUI
import Charts

/// Up to seven days of CPU, memory and network, with the apps behind the busy moments.
struct HistorySection: View {
    @EnvironmentObject var p: Preferences
    @ObservedObject private var store = HistoryStore.shared
    @State private var range = HistoryRange.day
    @State private var picked: Date?

    var body: some View {
        let now = Int(Date().timeIntervalSince1970)
        let start = Date(timeIntervalSince1970: TimeInterval(now - range.seconds))
        let points = store.points.filter { $0.t >= now - range.seconds }
        let buckets = HistoryMath.buckets(points, width: range.bucket)
        let domain = start...Date(timeIntervalSince1970: TimeInterval(now))
        let current = picked.flatMap { date in buckets.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
        VStack(spacing: 18) {
            HStack {
                Picker(p.t("Período", "Period"), selection: $range) { ForEach(HistoryRange.allCases) { Text($0.title(p)).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 300, alignment: .leading)
                Spacer()
                Button { CSVExporter.save(CSVExporter.minutes(points), name: "iVidiSystemMonitor-\(range.rawValue).csv") } label: { Label(p.t("Exportar CSV", "Export CSV"), systemImage: "square.and.arrow.up") }
                    .disabled(points.isEmpty)
            }
            if buckets.count < 2 {
                Card {
                    CardTitle(text: p.t("A recolher histórico", "Collecting history"), symbol: "clock.arrow.circlepath")
                    Text(p.keepHistory
                         ? p.t("Os gráficos aparecem daqui a uns minutos. A app guarda uma média por minuto, durante 7 dias, só neste Mac.", "Charts appear in a few minutes. The app keeps one average per minute, for 7 days, on this Mac only.")
                         : p.t("O histórico está desligado. Podes ligá-lo nas Definições.", "History is turned off. You can turn it on in Settings."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Card {
                    HStack {
                        CardTitle(text: p.t("Processador e memória", "Processor and memory"), symbol: "cpu")
                        Spacer()
                        legend(mintAccent, "CPU"); legend(violetAccent, p.t("Memória", "Memory"))
                    }
                    Chart {
                        ForEach(buckets) { b in
                            LineMark(x: .value("t", b.date), y: .value("CPU", b.cpu), series: .value("s", "c\(b.segment)")).foregroundStyle(mintAccent)
                            LineMark(x: .value("t", b.date), y: .value("Mem", b.mem), series: .value("s", "m\(b.segment)")).foregroundStyle(violetAccent)
                        }
                        if let current { RuleMark(x: .value("t", current.date)).foregroundStyle(.secondary.opacity(0.5)) }
                    }
                    .chartYScale(domain: 0...1).chartXScale(domain: domain)
                    .chartXAxis { timeAxis(domain) }
                    .chartYAxis { AxisMarks(position: .leading, values: [0, 0.5, 1]) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(Display.percent(d)) } } } }
                    .chartXSelection(value: $picked)
                    .frame(height: 190)
                    .accessibilityLabel(p.t("Processador e memória ao longo do tempo", "Processor and memory over time"))
                    Text(current.map(detail) ?? p.t("Passa o rato pelo gráfico para ver cada momento.", "Hover over the chart to inspect a moment."))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                BusyAppsCard(apps: HistoryMath.busiest(points))
                Card {
                    HStack {
                        CardTitle(text: p.t("Rede", "Network"), symbol: "network", color: blueAccent)
                        Spacer()
                        legend(blueAccent, "Download"); legend(pinkAccent, "Upload")
                    }
                    Chart(buckets) { b in
                        LineMark(x: .value("t", b.date), y: .value("D", b.down), series: .value("s", "d\(b.segment)")).foregroundStyle(blueAccent)
                        LineMark(x: .value("t", b.date), y: .value("U", b.up), series: .value("s", "u\(b.segment)")).foregroundStyle(pinkAccent)
                    }
                    .chartXScale(domain: domain)
                    .chartXAxis { timeAxis(domain) }
                    .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(Display.rate(d)) } } } }
                    .frame(height: 130)
                    .accessibilityLabel(p.t("Rede ao longo do tempo", "Network over time"))
                }
            }
        }
    }

    private func timeAxis(_ domain: ClosedRange<Date>) -> some AxisContent {
        AxisMarks(values: range.marks(from: domain.lowerBound, to: domain.upperBound)) { _ in
            AxisGridLine()
            if range == .week { AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(p.locale)) }
            else { AxisValueLabel(format: .dateTime.hour().minute().locale(p.locale)) }
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(text) }.font(.caption).foregroundStyle(.secondary)
    }

    private func detail(_ b: HistoryBucket) -> String {
        let time = b.date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(p.locale))
        var parts = [time, "CPU " + Display.percent(b.cpu), p.t("pico ", "peak ") + Display.percent(b.cpuPeak), p.t("memória ", "memory ") + Display.percent(b.mem)]
        if let app = b.app { parts.append(app) }
        return parts.joined(separator: " · ")
    }
}

private struct BusyAppsCard: View {
    let apps: [BusyApp]
    @EnvironmentObject var p: Preferences
    var body: some View {
        Card {
            CardTitle(text: p.t("Quem puxou pelo Mac", "What kept your Mac busy"), symbol: "flame", color: .orange)
            if apps.isEmpty {
                Text(p.t("Nenhum minuto com o processador acima de 50%.", "No minutes with the processor above 50%.")).font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                ForEach(apps) { InfoRow(title: $0.name, value: Display.minutes($0.minutes)) }
                Text(p.t("Tempo em que cada app foi a que mais usou o processador, com o total acima de 50%.", "Time each app was the heaviest one while total processor use was above 50%.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct HistorySettingsCard: View {
    @EnvironmentObject var p: Preferences
    @ObservedObject private var store = HistoryStore.shared
    @State private var confirming = false
    var body: some View {
        Card {
            CardTitle(text: p.t("Histórico", "History"), symbol: "clock.arrow.circlepath", color: mintAccent)
            Toggle(p.t("Guardar 7 dias de histórico", "Keep 7 days of history"), isOn: $p.keepHistory)
            HStack {
                Text(p.t("Uma média por minuto e o nome da app mais ativa, só neste Mac.", "One average per minute and the name of the busiest app, on this Mac only.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(p.t("Apagar histórico", "Delete history")) { confirming = true }.disabled(store.points.isEmpty)
            }
        }
        .confirmationDialog(p.t("Apagar todo o histórico?", "Delete all history?"), isPresented: $confirming, titleVisibility: .visible) {
            Button(p.t("Apagar", "Delete"), role: .destructive) { store.clear() }
            Button(p.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { Text(p.t("Não dá para recuperar.", "This cannot be undone.")) }
    }
}

struct DiskActivityCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: p.t("Atividade do disco", "Disk activity"), symbol: "arrow.left.arrow.right", color: .orange)
            InfoRow(title: p.t("Leitura", "Read"), value: Display.storage(m.snapshot.diskRead) + "/s")
            InfoRow(title: p.t("Escrita", "Write"), value: Display.storage(m.snapshot.diskWrite) + "/s")
        }
    }
}

struct BackgroundCard: View {
    @EnvironmentObject var p: Preferences
    @EnvironmentObject var m: Monitor
    var body: some View {
        Card {
            CardTitle(text: p.t("Em segundo plano", "In the background"), symbol: "gearshape.2", color: blueAccent)
            ForEach(m.background.prefix(8)) { item in
                HStack(spacing: 10) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Display.percent(item.cpu)).monospacedDigit().frame(width: 64, alignment: .trailing)
                    Text(Display.bytes(item.memory)).monospacedDigit().foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
                }.font(.system(size: 13))
            }
            Text(p.t("Processos da tua conta fora das apps abertas. O macOS não deixa ler os processos do sistema, como o Spotlight.", "Your account's processes outside open apps. macOS does not allow reading system processes such as Spotlight.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
