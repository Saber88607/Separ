import Foundation
import Network

protocol Upstream {
    /// Blocking. Returns a response whose ID and question match the query, or nil.
    func resolve(_ query: DNSMessage) -> [UInt8]?
}

func validated(_ response: [UInt8]?, for query: DNSMessage, id: UInt16) -> DNSMessage? {
    guard let response, let m = DNSMessage(response), m.isResponse, m.id == id,
          m.name == query.name, m.type == query.type, m.klass == query.klass else { return nil }
    return m
}

/// Plain DNS to the resolvers of the current network, UDP first and TCP for large answers.
final class PlainUpstream: Upstream {
    private let servers: () -> [String]
    private let port: UInt16

    init(port: UInt16 = 53, servers: @escaping () -> [String]) {
        self.servers = servers
        self.port = port
    }

    func resolve(_ query: DNSMessage) -> [UInt8]? {
        for server in servers().prefix(4) {
            var packet = query.bytes
            let id = UInt16.random(in: 0...UInt16.max)
            DNSMessage.setID(id, in: &packet)
            guard var answer = exchangeUDP(packet, server, query, id) else { continue }
            if answer.isTruncated, let full = validated(exchangeTCP(packet, server), for: query, id: id) { answer = full }
            var out = answer.bytes
            DNSMessage.setID(query.id, in: &out)
            return out
        }
        return nil
    }

    private func connect(_ server: String, _ type: Int32) -> Int32? {
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST
        hints.ai_socktype = type
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(server, String(port), &hints, &info) == 0, let info else { return nil }
        defer { freeaddrinfo(info) }
        let fd = socket(info.pointee.ai_family, type, 0)
        guard fd >= 0 else { return nil }
        Socket.setTimeout(fd, seconds: 2)
        guard Darwin.connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else { close(fd); return nil }
        return fd
    }

    private func exchangeUDP(_ packet: [UInt8], _ server: String, _ query: DNSMessage, _ id: UInt16) -> DNSMessage? {
        guard let fd = connect(server, SOCK_DGRAM) else { return nil }
        defer { close(fd) }
        guard send(fd, packet, packet.count, 0) == packet.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 65535)
        let deadline = Date().addingTimeInterval(2)
        // Ignore stray or spoofed packets and keep waiting for the real one.
        while Date() < deadline {
            let n = recv(fd, &buffer, buffer.count, 0)
            guard n > 0 else { return nil }
            if let m = validated(Array(buffer[0..<n]), for: query, id: id) { return m }
        }
        return nil
    }

    private func exchangeTCP(_ packet: [UInt8], _ server: String) -> [UInt8]? {
        guard let fd = connect(server, SOCK_STREAM) else { return nil }
        defer { close(fd) }
        guard Socket.writeFrame(fd, packet) else { return nil }
        return Socket.readFrame(fd)
    }
}

/// DNS over HTTPS (RFC 8484). Failures are reported, never downgraded to plain DNS.
final class DoHUpstream: Upstream {
    private let url: URL
    private let session: URLSession

    init(url: URL) {
        self.url = url
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 5
        c.httpMaximumConnectionsPerHost = 4
        c.httpCookieStorage = nil
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    deinit { session.invalidateAndCancel() }

    func resolve(_ query: DNSMessage) -> [UInt8]? {
        var packet = query.bytes
        DNSMessage.setID(0, in: &packet)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(packet)
        request.setValue("application/dns-message", forHTTPHeaderField: "Content-Type")
        request.setValue("application/dns-message", forHTTPHeaderField: "Accept")

        let done = DispatchSemaphore(value: 0)
        var result: [UInt8]?
        session.dataTask(with: request) { data, response, _ in
            if let data, (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 65535 { result = Array(data) }
            done.signal()
        }.resume()
        done.wait()
        guard let m = validated(result, for: query, id: 0) else { return nil }
        var out = m.bytes
        DNSMessage.setID(query.id, in: &out)
        return out
    }
}

/// DNS over TLS (RFC 7858). Connections are reused, one query at a time each.
final class DoTUpstream: Upstream {
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "separ.dot", attributes: .concurrent)
    private let lock = NSLock()
    private var idle: [NWConnection] = []

    init(host: String, port: UInt16) { self.host = host; self.port = port }

    deinit { idle.forEach { $0.cancel() } }

    func resolve(_ query: DNSMessage) -> [UInt8]? {
        // A reused connection may have been closed by the server; then one fresh attempt is made.
        while let connection = lock.withLock({ idle.popLast() }) {
            if let answer = exchange(connection, query) { return answer }
        }
        guard let connection = open() else { return nil }
        return exchange(connection, query)
    }

    private func open() -> NWConnection? {
        let connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tls)
        let done = DispatchSemaphore(value: 0)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled: done.signal()
            default: break
            }
        }
        connection.start(queue: queue)
        guard done.wait(timeout: .now() + 5) == .success, connection.state == .ready else { connection.cancel(); return nil }
        return connection
    }

    private func exchange(_ connection: NWConnection, _ query: DNSMessage) -> [UInt8]? {
        var packet = query.bytes
        let id = UInt16.random(in: 0...UInt16.max)
        DNSMessage.setID(id, in: &packet)
        connection.send(content: Data(DNSMessage.pack(UInt16(packet.count)) + packet), completion: .idempotent)
        guard let head = receive(connection, 2),
              let body = receive(connection, max(12, Int(DNSMessage.u16(head, 0)))),
              let m = validated(body, for: query, id: id) else { connection.cancel(); return nil }
        lock.withLock { if idle.count < 8 { idle.append(connection) } else { connection.cancel() } }
        var out = m.bytes
        DNSMessage.setID(query.id, in: &out)
        return out
    }

    private func receive(_ connection: NWConnection, _ count: Int) -> [UInt8]? {
        let done = DispatchSemaphore(value: 0), box = Box()
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
            box.data = data
            done.signal()
        }
        guard done.wait(timeout: .now() + 5) == .success, let data = box.data, data.count == count else { return nil }
        return Array(data)
    }

    private final class Box { var data: Data? }
}

/// Tries servers in order, starting from the one that last worked.
final class FailoverUpstream: Upstream {
    private let upstreams: [Upstream]
    private let lock = NSLock()
    private var preferred = 0

    init(_ upstreams: [Upstream]) { self.upstreams = upstreams }

    func resolve(_ query: DNSMessage) -> [UInt8]? {
        let start = lock.withLock { preferred }
        for i in 0..<upstreams.count {
            let index = (start + i) % upstreams.count
            if let answer = upstreams[index].resolve(query) {
                lock.withLock { preferred = index }
                return answer
            }
        }
        return nil
    }
}

extension DNSEndpoint {
    var upstream: Upstream {
        switch self {
        case .plain(let ip): return PlainUpstream { [ip] }
        case .doh(let url): return DoHUpstream(url: url)
        case .dot(let host, let port): return DoTUpstream(host: host, port: port)
        }
    }
}

public enum DNSProbe {
    /// Seconds for one lookup, or nil without an answer. A first lookup opens the connection,
    /// so the result is what everyday use feels like.
    public static func latency(of endpoint: DNSEndpoint) async -> TimeInterval? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let upstream = endpoint.upstream
                func lookup() -> Bool {
                    guard let bytes = upstream.resolve(DNSMessage(DNSMessage.query(name: "example.com"))!),
                          let m = DNSMessage(bytes) else { return false }
                    return m.rcode == 0 && m.answerCount > 0
                }
                guard lookup() else { return continuation.resume(returning: nil) }
                let start = DispatchTime.now().uptimeNanoseconds
                let ok = lookup()
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
                continuation.resume(returning: ok ? elapsed : nil)
            }
        }
    }
}
