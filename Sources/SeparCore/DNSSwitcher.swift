import Foundation

/// Turns custom DNS on and off, remembering what each network service had before.
/// The backup is on disk, so turning off works even after a crash or restart.
public final class DNSSwitcher {
    struct Entry: Codable, Equatable {
        var original: [String]
        /// Every value we may have written; tells our settings apart from later manual edits.
        var applied: [[String]]
    }

    private let settings: NetworkSettings
    private let backupURL: URL

    public static var defaultBackupURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Separ/backup.json")
    }

    public init(settings: NetworkSettings = SystemNetworkSettings(), backupURL: URL = DNSSwitcher.defaultBackupURL) {
        self.settings = settings
        self.backupURL = backupURL
    }

    public var isEnabled: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    public func enable(_ servers: [String]) throws {
        let services = try settings.services()
        guard !services.isEmpty else { throw DNSError.noServices }

        var backup = try loadBackup()
        for service in services {
            let current = try settings.dnsServers(of: service)
            if var entry = backup[service], entry.applied.contains(current) {
                entry.applied.removeAll { $0 == servers }
                entry.applied.append(servers)   // newest last
                backup[service] = entry
            } else {
                backup[service] = Entry(original: current, applied: [servers])
            }
        }
        // Saved before anything changes.
        try save(backup)
        do {
            try settings.setDNS(services.map { ($0, servers) })
        } catch {
            try? disable()
            throw error
        }
    }

    public func disable() throws {
        let backup = try loadBackup()
        let existing = Set(try settings.services())
        var changes: [(service: String, servers: [String])] = []
        for (service, entry) in backup.sorted(by: { $0.key < $1.key }) where existing.contains(service) {
            let current = try settings.dnsServers(of: service)
            // Leave alone anything the user changed by hand in the meantime.
            if entry.applied.contains(current), current != entry.original { changes.append((service, entry.original)) }
        }
        if !changes.isEmpty { try settings.setDNS(changes) }
        if isEnabled { try FileManager.default.removeItem(at: backupURL) }
    }

    private func loadBackup() throws -> [String: Entry] {
        guard isEnabled else { return [:] }
        return try JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: backupURL))
    }

    private func save(_ backup: [String: Entry]) throws {
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(backup).write(to: backupURL, options: .atomic)
    }
}
