import Foundation

/// Plain servers are written straight into macOS settings. For DoH/DoT, macOS is pointed at a
/// local server that forwards every query over the encrypted connection.
public final class DNSController {
    static let loopback = "127.0.0.1"

    private let switcher: DNSSwitcher
    private let port: UInt16
    private var server: DNSServer?

    public convenience init() { self.init(switcher: DNSSwitcher(), port: 53) }

    init(switcher: DNSSwitcher, port: UInt16) {
        self.switcher = switcher
        self.port = port
    }

    public var isEnabled: Bool { switcher.isEnabled }

    public func enable(_ endpoints: [DNSEndpoint]) throws {
        let plain = endpoints.compactMap { e -> String? in if case .plain(let ip) = e { return ip } else { return nil } }
        guard plain.isEmpty || plain.count == endpoints.count else { throw DNSError.mixedServers }
        guard plain.isEmpty else { return try switcher.enable(plain) }

        try startServer(endpoints)
        do { try switcher.enable([Self.loopback]) } catch { stopServer(); throw error }
    }

    public func disable() throws {
        // Settings first, so lookups never point at a stopped server.
        try switcher.disable()
        stopServer()
    }

    func startServer(_ endpoints: [DNSEndpoint]) throws {
        stopServer()
        let upstream = FailoverUpstream(endpoints.map(\.upstream))
        // The encrypted server's own name can't be resolved through itself, so that single lookup
        // uses the network's normal DNS. TLS certificates still prove the server's identity.
        let hosts = Set(endpoints.compactMap(\.hostToBootstrap))
        let before = ActiveDNS.servers()
        let bootstrap = PlainUpstream {
            var seen = Set<String>()
            return (ActiveDNS.servers() + before).filter { seen.insert($0).inserted }
        }
        for host in hosts {
            guard let q = DNSMessage(DNSMessage.query(name: host)), bootstrap.resolve(q) != nil
            else { throw DNSError.serverUnreachable }
        }

        let new = DNSServer(port: port) { query in
            let source: Upstream = hosts.contains(query.name) ? bootstrap : upstream
            return source.resolve(query) ?? query.errorResponse(DNSRCode.serverFailure)
        }
        // Prove the whole path works before touching system settings.
        let probe = DNSMessage(DNSMessage.query(name: "example.com"))!
        guard upstream.resolve(probe) != nil else { throw DNSError.serverUnreachable }
        try new.start()
        guard let bytes = PlainUpstream(port: port, servers: { [Self.loopback] }).resolve(probe),
              DNSMessage(bytes)?.rcode == 0 else { new.stop(); throw DNSError.serverUnreachable }
        server = new
    }

    func stopServer() {
        server?.stop()
        server = nil
    }
}

/// A tiny second process that restores DNS if the app dies while custom DNS is on.
public enum Watchdog {
    public static let flag = "--restore-dns-when-exits"

    public static func run(pid: pid_t) {
        while kill(pid, 0) == 0 { sleep(1) }
        let switcher = DNSSwitcher()
        if switcher.isEnabled { try? switcher.disable() }
    }
}
