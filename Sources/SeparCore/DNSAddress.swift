import Foundation

public enum DNSAddress {
    static func asciiDigits(_ input: String) -> String {
        String(input.trimmingCharacters(in: .whitespacesAndNewlines).map { c -> Character in
            guard !c.isASCII, let digit = c.wholeNumberValue, (0...9).contains(digit) else { return c }
            return Character(String(digit))
        })
    }

    /// Returns the canonical IPv4/IPv6 address, or nil. Persian and Arabic digits are accepted.
    public static func normalize(_ input: String) -> String? {
        let text = asciiDigits(input)
        var v4 = in_addr(), v6 = in6_addr()
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        if inet_pton(AF_INET, text, &v4) == 1 {
            guard v4.s_addr != 0, inet_ntop(AF_INET, &v4, &buffer, socklen_t(buffer.count)) != nil else { return nil }
            return String(cString: buffer)
        }
        if inet_pton(AF_INET6, text, &v6) == 1 {
            guard inet_ntop(AF_INET6, &v6, &buffer, socklen_t(buffer.count)) != nil else { return nil }
            let result = String(cString: buffer)
            return result == "::" ? nil : result
        }
        return nil
    }
}

public enum DNSEndpoint: Equatable, CustomStringConvertible {
    case plain(String)
    case doh(URL)
    case dot(host: String, port: UInt16)

    /// Accepts "1.1.1.1", "https://host/dns-query" and "tls://host[:port]".
    public init?(_ input: String) {
        if let ip = DNSAddress.normalize(input) { self = .plain(ip); return }
        guard var parts = URLComponents(string: DNSAddress.asciiDigits(input)),
              let host = parts.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        switch parts.scheme?.lowercased() {
        case "https":
            if parts.path.isEmpty || parts.path == "/" { parts.path = "/dns-query" }
            guard let url = parts.url else { return nil }
            self = .doh(url)
        case "tls":
            guard parts.path.isEmpty || parts.path == "/", parts.query == nil else { return nil }
            self = .dot(host: host.lowercased(), port: UInt16(parts.port ?? 853))
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .plain(let ip): return ip
        case .doh(let url): return url.absoluteString
        case .dot(let host, let port):
            return "tls://" + (host.contains(":") ? "[\(host)]" : host) + (port == 853 ? "" : ":\(port)")
        }
    }

    public var isEncrypted: Bool { if case .plain = self { return false } else { return true } }

    /// Server name that must be looked up outside the encrypted resolver itself.
    var hostToBootstrap: String? {
        let host: String?
        switch self {
        case .plain: host = nil
        case .doh(let url): host = url.host?.lowercased()
        case .dot(let name, _): host = name
        }
        guard let host, DNSAddress.normalize(host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))) == nil else { return nil }
        return host.hasSuffix(".") ? String(host.dropLast()) : host
    }
}
