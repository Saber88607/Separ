import Foundation
import SystemConfiguration

public protocol NetworkSettings {
    /// Enabled network services backed by real hardware (VPN services are left alone).
    func services() throws -> [String]
    /// Manually configured DNS servers; empty means "automatic (DHCP)".
    func dnsServers(of service: String) throws -> [String]
    /// Applies all changes, asking for an administrator password only if macOS requires it.
    func setDNS(_ changes: [(service: String, servers: [String])]) throws
}

public enum DNSError: Error, Equatable {
    case noServices
    case cancelled
    case notApplied([String])
    case command(String)
    case serverUnreachable
    case mixedServers
}

/// Uses Apple's `networksetup` tool.
public struct SystemNetworkSettings: NetworkSettings {
    private static let tool = "/usr/sbin/networksetup"

    public init() {}

    public func services() throws -> [String] {
        Self.parseServices(try run(Self.tool, ["-listnetworkserviceorder"]))
    }

    public func dnsServers(of service: String) throws -> [String] {
        try run(Self.tool, ["-getdnsservers", service])
            .split(separator: "\n").compactMap { DNSAddress.normalize(String($0)) }
    }

    public func setDNS(_ changes: [(service: String, servers: [String])]) throws {
        for c in changes { _ = try? run(Self.tool, Self.arguments(c)) }
        // networksetup can fail while exiting with 0, so trust only what is read back.
        let failed = try changes.filter { try dnsServers(of: $0.service) != $0.servers }
        guard !failed.isEmpty else { return }

        let command = failed.map { ([Self.tool] + Self.arguments($0)).map(Self.quote).joined(separator: " ") }
            .joined(separator: " && ")
        do {
            _ = try run("/usr/bin/osascript", [
                "-e", "on run argv",
                "-e", "do shell script (item 1 of argv) with administrator privileges",
                "-e", "end run", command,
            ])
        } catch DNSError.command(let message) where message.contains("-128") {
            throw DNSError.cancelled
        }
        let stillFailed = try failed.filter { try dnsServers(of: $0.service) != $0.servers }
        if !stillFailed.isEmpty { throw DNSError.notApplied(stillFailed.map(\.service)) }
    }

    static func arguments(_ c: (service: String, servers: [String])) -> [String] {
        ["-setdnsservers", c.service] + (c.servers.isEmpty ? ["empty"] : c.servers)
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Entries are pairs of lines: "(1) Wi-Fi" then "(Hardware Port: Wi-Fi, Device: en0)".
    /// Disabled services use "(*)" and VPNs have an empty device.
    static func parseServices(_ output: String) -> [String] {
        var result: [String] = [], name: String?
        for line in output.split(separator: "\n").map(String.init) {
            if line.hasPrefix("(Hardware Port:") {
                if let name, let device = line.range(of: ", Device: ", options: .backwards),
                   line[device.upperBound...].dropLast().contains(where: { !$0.isWhitespace }) {
                    result.append(name)
                }
                name = nil
            } else if line.hasPrefix("("), let end = line.range(of: ") ") {
                let index = line[line.index(after: line.startIndex)..<end.lowerBound]
                name = Int(index) != nil ? String(line[end.upperBound...]) : nil
            }
        }
        return result
    }

    private func run(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DNSError.command(output) }
        return output
    }
}

enum ActiveDNS {
    /// Resolvers in effect now, then those the current network assigned by itself. Loopback is excluded.
    static func servers() -> [String] {
        guard let store = SCDynamicStoreCreate(nil, "Separ" as CFString, nil, nil) else { return [] }
        func value(_ key: String) -> [String: Any] {
            SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:]
        }
        func addresses(_ key: String) -> [String] { value(key)["ServerAddresses"] as? [String] ?? [] }
        var found = addresses("State:/Network/Global/DNS")
        for family in ["IPv4", "IPv6"] {
            if let service = value("State:/Network/Global/\(family)")["PrimaryService"] as? String {
                found += addresses("State:/Network/Service/\(service)/DNS")
            }
        }
        return found.filter { !$0.hasPrefix("127.") && $0 != "::1" }
    }
}
