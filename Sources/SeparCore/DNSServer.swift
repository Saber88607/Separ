import Foundation

enum Socket {
    static func setTimeout(_ fd: Int32, seconds: Int) {
        var tv = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, size)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    }

    static func readExactly(_ fd: Int32, _ count: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: count), got = 0
        while got < count {
            let n = out.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, count - got, 0) }
            guard n > 0 else { return nil }
            got += n
        }
        return out
    }

    /// DNS over TCP frames: two length bytes, then the message.
    static func readFrame(_ fd: Int32) -> [UInt8]? {
        guard let head = readExactly(fd, 2) else { return nil }
        let length = Int(DNSMessage.u16(head, 0))
        return length >= 12 ? readExactly(fd, length) : nil
    }

    static func writeFrame(_ fd: Int32, _ message: [UInt8]) -> Bool {
        guard message.count <= 65535 else { return false }
        let data = DNSMessage.pack(UInt16(message.count)) + message
        var sent = 0
        while sent < data.count {
            let n = data.withUnsafeBytes { send(fd, $0.baseAddress! + sent, data.count - sent, 0) }
            guard n > 0 else { return false }
            sent += n
        }
        return true
    }
}

struct ServerError: LocalizedError {
    let errorDescription: String?
    init(_ step: String, port: UInt16) {
        errorDescription = "\(step) (port \(port)): \(String(cString: strerror(errno)))"
    }
}

/// Loopback-only DNS listener on UDP and TCP.
final class DNSServer {
    private let port: UInt16
    private let handler: (DNSMessage) -> [UInt8]
    private let ioQueue = DispatchQueue(label: "separ.io")
    private let workers = OperationQueue()
    private let connections = OperationQueue()
    private let lock = NSLock()
    private var udp: Int32 = -1
    private var sources: [DispatchSourceRead] = []

    init(port: UInt16, handler: @escaping (DNSMessage) -> [UInt8]) {
        self.port = port
        self.handler = handler
        workers.maxConcurrentOperationCount = 48
        workers.qualityOfService = .userInitiated
        connections.maxConcurrentOperationCount = 16
        connections.qualityOfService = .userInitiated
    }

    func start() throws {
        let u = try open(SOCK_DGRAM)
        let t: Int32
        do { t = try open(SOCK_STREAM) } catch { close(u); throw error }
        guard listen(t, 32) == 0 else {
            let e = ServerError("listen", port: port); close(u); close(t); throw e
        }
        lock.withLock { udp = u }

        let us = DispatchSource.makeReadSource(fileDescriptor: u, queue: ioQueue)
        us.setEventHandler { [weak self] in self?.receive(u) }
        us.setCancelHandler { close(u) }
        let ts = DispatchSource.makeReadSource(fileDescriptor: t, queue: ioQueue)
        ts.setEventHandler { [weak self] in self?.accept(t) }
        ts.setCancelHandler { close(t) }
        sources = [us, ts]
        sources.forEach { $0.resume() }
    }

    func stop() {
        lock.withLock { udp = -1 }   // late workers must not write to a recycled descriptor
        sources.forEach { $0.cancel() }
        sources = []
        ioQueue.sync {}
    }

    /// macOS lets ordinary users bind port 53 only on the wildcard address, so the socket is
    /// pinned to lo0 to keep the resolver unreachable from the network.
    private func open(_ type: Int32) throws -> Int32 {
        let fd = socket(AF_INET, type, 0)
        guard fd >= 0 else { throw ServerError("socket", port: port) }
        func fail(_ step: String) -> ServerError { let e = ServerError(step, port: port); close(fd); return e }

        var loopback = if_nametoindex("lo0")
        guard loopback != 0, setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &loopback, 4) == 0 else { throw fail("restrict to lo0") }
        if type == SOCK_STREAM {
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
        }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0 else { throw fail("bind") }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        return fd
    }

    private static func isLoopback(_ a: sockaddr_in) -> Bool { UInt32(bigEndian: a.sin_addr.s_addr) >> 24 == 127 }

    private func receive(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard n > 0 else { return }
            guard Self.isLoopback(from), workers.operationCount < 1000,
                  let query = DNSMessage(Array(buffer[0..<n])), !query.isResponse else { continue }
            let peer = from
            workers.addOperation { [weak self] in
                guard let self else { return }
                var reply = self.handler(query)
                if reply.count > query.udpPayloadLimit, let m = DNSMessage(reply) { reply = m.truncated() }
                self.lock.withLock {
                    guard self.udp >= 0 else { return }
                    var to = peer
                    _ = withUnsafePointer(to: &to) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            sendto(self.udp, reply, reply.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
            }
        }
    }

    private func accept(_ fd: Int32) {
        while true {
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let client = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(fd, $0, &length) }
            }
            guard client >= 0 else { return }
            guard Self.isLoopback(from), connections.operationCount < 64 else { close(client); continue }
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            Socket.setTimeout(client, seconds: 5)
            connections.addOperation { [weak self] in
                defer { close(client) }
                while let self, let frame = Socket.readFrame(client), let q = DNSMessage(frame), !q.isResponse {
                    guard Socket.writeFrame(client, self.handler(q)) else { return }
                }
            }
        }
    }
}
