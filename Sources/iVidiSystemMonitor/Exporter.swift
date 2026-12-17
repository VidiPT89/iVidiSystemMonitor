import AppKit
import UniformTypeIdentifiers

enum CSVExporter {
    static func history(_ samples: [Sample]) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["time,cpu_percent,memory_percent,gpu_percent,download_bytes_per_s,upload_bytes_per_s"]
        for s in samples {
            lines.append([formatter.string(from: s.date), pct(s.cpu), pct(s.memory), pct(s.gpu), String(Int(s.download)), String(Int(s.upload))].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func minutes(_ points: [HistoryPoint]) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["time,cpu_percent,memory_percent,gpu_percent,download_bytes_per_s,upload_bytes_per_s,busiest_app"]
        for p in points {
            lines.append([formatter.string(from: p.date), pct(p.cpu), pct(p.mem), pct(p.gpu), String(Int(p.down)), String(Int(p.up)), field(p.app ?? "")].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func apps(_ apps: [AppUsage]) -> String {
        var lines = ["app,bundle_id,cpu_percent_of_one_core,memory_bytes"]
        for a in apps { lines.append([field(a.name), field(a.id), pct(a.cpu), String(Int(a.memory))].joined(separator: ",")) }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func pct(_ value: Double) -> String { String(format: "%.1f", value * 100) }

    /// Quotes a CSV field and neutralises spreadsheet formulas.
    static func field(_ text: String) -> String {
        var t = text
        if let first = t.first, "=+-@".contains(first) { t = "'" + t }
        return "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    @MainActor static func save(_ text: String, name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = name
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal() }
    }
}

struct LargeFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let size: Double
}

/// Finds large files in the user's folders. Library and hidden files are skipped,
/// and deleting only moves a file to the Trash.
@MainActor final class LargeFileScanner: ObservableObject {
    static let shared = LargeFileScanner()
    @Published private(set) var scanning = false
    @Published private(set) var scanned = 0
    @Published private(set) var files: [LargeFile] = []
    @Published private(set) var finished = false
    /// Name of the last file that could not be moved to the Trash.
    @Published private(set) var trashFailed: String?
    private var task: Task<Void, Never>?

    /// Folder the user granted in the sandbox; kept open while its results are listed so Trash works.
    private var grantedFolder: URL?

    /// In the App Store build the user picks the folder, because the sandbox hides the home folder.
    func chooseAndScan(minimum: Double, prompt: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory().components(separatedBy: "/Library/Containers/").first ?? NSHomeDirectory())
        panel.prompt = prompt
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        grantedFolder?.stopAccessingSecurityScopedResource()
        grantedFolder = url.startAccessingSecurityScopedResource() ? url : nil
        scan(minimum: minimum, root: url)
    }

    func scan(minimum: Double, root: URL? = nil) {
        guard !scanning else { return }
        scanning = true; finished = false; scanned = 0; files = []; trashFailed = nil
        let home = root ?? FileManager.default.homeDirectoryForCurrentUser
        let pickedRoot = root != nil
        task = Task.detached(priority: .utility) {
            let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
            var found: [LargeFile] = []
            var count = 0
            let roots = ((try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .filter { pickedRoot || $0.lastPathComponent != "Library" }
            for root in roots {
                if Task.isCancelled { break }
                let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                var single: URL? = enumerator == nil ? root : nil
                while let url = (enumerator?.nextObject() as? URL) ?? single {
                    single = nil
                    if Task.isCancelled { break }
                    count += 1
                    guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                    let size = Double(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
                    if size >= minimum { found.append(LargeFile(url: url, size: size)) }
                    if count % 2000 == 0 { let c = count; await MainActor.run { self.scanned = c } }
                }
            }
            let sorted = Array(found.sorted { $0.size > $1.size }.prefix(100))
            let total = count
            await MainActor.run { self.files = sorted; self.scanned = total; self.scanning = false; self.finished = true }
        }
    }

    func cancel() { task?.cancel() }

    func trash(_ file: LargeFile) {
        guard (try? FileManager.default.trashItem(at: file.url, resultingItemURL: nil)) != nil else { trashFailed = file.url.lastPathComponent; return }
        trashFailed = nil
        files.removeAll { $0.url == file.url }
    }
}
