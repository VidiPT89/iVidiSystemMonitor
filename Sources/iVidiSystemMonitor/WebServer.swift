import Foundation
import Network
import os

private let webLog = Logger(subsystem: "dev.ividi.iSystemMonitor", category: "web")

/// Optional read-only web dashboard and JSON API. Off by default; every API call needs the passkey.
/// Bound to this Mac only unless the user enables local network access.
final class WebServer: @unchecked Sendable {
    static let shared = WebServer()
    private let queue = DispatchQueue(label: "dev.ividi.iSystemMonitor.web")
    private let lock = NSLock()
    private var listener: NWListener?
    private var payload = Data("{}".utf8)
    private var appsPayload = Data("[]".utf8)
    private var key = ""
    private var allowed: Set<String> = []
    private(set) var running = false

    struct Config: Equatable { var enabled: Bool; var lan: Bool; var port: Int; var key: String; var allowed: String }
    private var config: Config?

    func apply(_ config: Config) {
        lock.lock()
        let changed = config != self.config
        self.config = config
        key = config.key
        allowed = Set(config.allowed.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" }).map(String.init))
        lock.unlock()
        guard changed else { return }
        stop()
        if config.enabled { start(config) }
    }

    func update(metrics: Data, apps: Data) {
        lock.lock(); payload = metrics; appsPayload = apps; lock.unlock()
    }

    private func start(_ config: Config) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: config.port)), config.port > 1023 else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // With a required local endpoint the port must not be passed again, or NWListener fails with EINVAL.
        let made: NWListener?
        if config.lan {
            made = try? NWListener(using: parameters, on: port)
        } else {
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
            made = try? NWListener(using: parameters)
        }
        guard let listener = made else { webLog.error("web server could not start on port \(config.port, privacy: .public)"); return }
        listener.stateUpdateHandler = { state in if case .failed(let error) = state { webLog.error("web server failed: \(String(describing: error), privacy: .public)") } }
        listener.newConnectionHandler = { [weak self] connection in self?.handle(connection) }
        listener.start(queue: queue)
        lock.lock(); self.listener = listener; running = true; lock.unlock()
    }

    private func stop() {
        lock.lock(); listener?.cancel(); listener = nil; running = false; lock.unlock()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        if case let .hostPort(host, _) = connection.endpoint {
            lock.lock(); let list = allowed; lock.unlock()
            let address = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
            if !WebAuth.ipAllowed(address, allowed: list) { respond(connection, status: "403 Forbidden", type: "text/plain", body: Data("Forbidden".utf8)); return }
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else { connection.cancel(); return }
            self.route(request, connection)
        }
    }

    private func route(_ request: String, _ connection: NWConnection) {
        let lines = request.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else { respond(connection, status: "405 Method Not Allowed", type: "text/plain", body: Data()); return }
        let path = String(parts[1].split(separator: "?").first ?? "")
        let header = lines.first { $0.lowercased().hasPrefix("x-api-key:") }?.split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        lock.lock(); let expected = key; let metrics = payload; let apps = appsPayload; lock.unlock()
        switch path {
        case "/":
            respond(connection, status: "200 OK", type: "text/html; charset=utf-8", body: Data(WebPage.html.utf8))
        case "/api/metrics", "/api/apps":
            guard WebAuth.keyMatches(header, expected) else { respond(connection, status: "401 Unauthorized", type: "application/json", body: Data("{\"error\":\"invalid key\"}".utf8)); return }
            respond(connection, status: "200 OK", type: "application/json", body: path == "/api/apps" ? apps : metrics)
        default:
            respond(connection, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func respond(_ connection: NWConnection, status: String, type: String, body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }
}

enum WebAuth {
    /// Constant-time comparison so response timing does not reveal the key.
    static func keyMatches(_ given: String, _ expected: String) -> Bool {
        let a = Array(given.utf8), b = Array(expected.utf8)
        guard !b.isEmpty, a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func ipAllowed(_ address: String, allowed: Set<String>) -> Bool {
        if address == "127.0.0.1" || address == "::1" { return true }
        return allowed.isEmpty || allowed.contains(address)
    }
}

struct WebMetrics: Codable {
    var time: Date
    var cpu: Double
    var cores: [Double]
    var memoryUsed: Double
    var memoryTotal: Double
    var memoryFree: Double
    var memoryCached: Double
    var swap: Double
    var gpu: Double?
    var download: Double
    var upload: Double
    var disks: [Disk]
    var battery: Double?
    var thermal: String
    struct Disk: Codable { var name: String; var total: Double; var free: Double }

    init(_ s: Snapshot) {
        time = Date(); cpu = s.cpu; cores = s.cores
        memoryUsed = s.memoryUsed; memoryTotal = s.memoryTotal; memoryFree = s.memoryFree; memoryCached = s.memoryCached; swap = s.swapUsed
        gpu = s.gpu?.utilization; download = s.download; upload = s.upload
        disks = s.volumes.map { Disk(name: $0.name, total: $0.total, free: $0.free) }
        battery = s.battery
        switch s.thermal { case .nominal: thermal = "nominal"; case .fair: thermal = "fair"; case .serious: thermal = "serious"; case .critical: thermal = "critical"; @unknown default: thermal = "unknown" }
    }
}

enum WebPage {
    static let html = """
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>iVidiSystemMonitor</title><style>
    body{font:15px -apple-system,system-ui,sans-serif;background:#111418;color:#e8ecef;margin:0;padding:32px}
    h1{font-size:22px;margin:0 0 4px}p{color:#8b949e;margin:0 0 24px}
    .grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:16px}
    .card{background:#1b1f24;border-radius:16px;padding:18px}.label{font-size:11px;letter-spacing:.12em;color:#8b949e}
    .value{font-size:30px;font-weight:600;margin-top:8px}.bar{height:6px;border-radius:3px;background:#2a3038;margin-top:12px;overflow:hidden}
    .bar i{display:block;height:100%;background:#2ec29e;transition:width .6s}input{background:#1b1f24;color:inherit;border:1px solid #333;border-radius:8px;padding:8px;width:320px}
    </style></head><body><h1>iVidiSystemMonitor</h1><p id="status">Enter the passkey shown in the app's Settings.</p>
    <p><input id="key" type="password" placeholder="Passkey" autocomplete="off"></p><div class="grid" id="grid"></div>
    <script>
    const k=document.getElementById('key');k.value=sessionStorage.getItem('k')||'';k.onchange=()=>{sessionStorage.setItem('k',k.value);load()};
    const pct=v=>Math.round(v*100)+'%',bytes=v=>{const u=['B','KB','MB','GB','TB'];let i=0;while(v>=1024&&i<4){v/=1024;i++}return v.toFixed(i?1:0)+' '+u[i]};
    function card(l,v,f){const d=document.createElement('div');d.className='card';d.innerHTML='<div class="label"></div><div class="value"></div>'+(f==null?'':'<div class="bar"><i></i></div>');d.children[0].textContent=l;d.children[1].textContent=v;if(f!=null)d.querySelector('i').style.width=Math.min(100,f*100)+'%';return d}
    async function load(){if(!k.value)return;try{const r=await fetch('/api/metrics',{headers:{'X-API-Key':k.value}});
    if(!r.ok){document.getElementById('status').textContent='Invalid passkey.';return}const m=await r.json();document.getElementById('status').textContent='Live · updated '+new Date().toLocaleTimeString();
    const g=document.getElementById('grid');g.replaceChildren(card('CPU',pct(m.cpu),m.cpu),card('MEMORY',bytes(m.memoryUsed)+' / '+bytes(m.memoryTotal),m.memoryUsed/m.memoryTotal),
    card('GPU',m.gpu==null?'—':pct(m.gpu),m.gpu),card('NETWORK','↓ '+bytes(m.download)+'/s  ↑ '+bytes(m.upload)+'/s',null),
    ...m.disks.map(d=>card('DISK · '+d.name,bytes(d.free)+' free',1-d.free/d.total)),card('BATTERY',m.battery==null?'AC power':pct(m.battery),m.battery))}catch(e){}}
    load();setInterval(load,2000);
    </script></body></html>
    """
}
