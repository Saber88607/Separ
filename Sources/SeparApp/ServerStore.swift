import Foundation
import SeparCore

struct Server: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var addresses: [String]

    var endpoints: [DNSEndpoint] { addresses.compactMap(DNSEndpoint.init) }

    var kind: String {
        switch endpoints.first {
        case .doh: return "DoH"
        case .dot: return "DoT"
        default: return "IP"
        }
    }

    static let presets = [
        Server(id: "cloudflare", name: "Cloudflare", addresses: ["1.1.1.1", "1.0.0.1"]),
        Server(id: "google", name: "Google", addresses: ["8.8.8.8", "8.8.4.4"]),
        Server(id: "quad9-doh", name: "Quad9", addresses: ["https://9.9.9.9/dns-query"]),
        Server(id: "adguard-dot", name: "AdGuard DNS", addresses: ["tls://94.140.14.14"]),
    ]
}

/// Custom servers and the current choice, kept in the app's preferences.
struct ServerStore {
    let defaults: UserDefaults

    var custom: [Server] {
        get { defaults.data(forKey: "servers").flatMap { try? JSONDecoder().decode([Server].self, from: $0) } ?? [] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "servers") }
    }

    var language: Language {
        get { defaults.string(forKey: "language").flatMap(Language.init) ?? .fa }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "language") }
    }

    var selectedID: String {
        get { defaults.string(forKey: "selected") ?? Server.presets[0].id }
        nonmutating set { defaults.set(newValue, forKey: "selected") }
    }
}
