import Foundation
import Testing
@testable import SeparCore

final class FakeSettings: NetworkSettings {
    var dns: [String: [String]]
    var failAfter: Int?
    init(_ dns: [String: [String]]) { self.dns = dns }
    func services() throws -> [String] { dns.keys.sorted() }
    func dnsServers(of service: String) throws -> [String] { dns[service]! }
    func setDNS(_ changes: [(service: String, servers: [String])]) throws {
        for (i, c) in changes.enumerated() {
            if i == failAfter { failAfter = nil; throw DNSError.cancelled }
            dns[c.service] = c.servers
        }
    }
}

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("separ-\(UUID().uuidString)/backup.json")
}

private let original = ["Wi-Fi": ["4.2.2.4", "8.8.8.8"], "Ethernet": []]

@Test func addresses() {
    #expect(DNSAddress.normalize(" 1.1.1.1 ") == "1.1.1.1")
    #expect(DNSAddress.normalize("۸.۸.۸.۸") == "8.8.8.8")
    #expect(DNSAddress.normalize("2606:4700:4700:0::1111") == "2606:4700:4700::1111")
    for bad in ["", "1.1.1", "256.1.1.1", "0.0.0.0", "::", "dns.google", "1.1.1.1; ls"] {
        #expect(DNSAddress.normalize(bad) == nil)
    }
}

@Test func enableThenDisableRestoresEverything() throws {
    let fake = FakeSettings(original), file = tempFile()
    try DNSSwitcher(settings: fake, backupURL: file).enable(["1.1.1.1"])
    #expect(fake.dns == ["Wi-Fi": ["1.1.1.1"], "Ethernet": ["1.1.1.1"]])
    // A new instance stands in for an app restart.
    let restarted = DNSSwitcher(settings: fake, backupURL: file)
    #expect(restarted.isEnabled)
    try restarted.disable()
    #expect(fake.dns == original)
    #expect(!restarted.isEnabled)
}

@Test func enablingTwiceKeepsTheFirstBackup() throws {
    let fake = FakeSettings(original), s = DNSSwitcher(settings: fake, backupURL: tempFile())
    try s.enable(["1.1.1.1"])
    try s.enable(["9.9.9.9"])
    try s.disable()
    #expect(fake.dns == original)
}

@Test func partialFailureRollsBack() throws {
    let fake = FakeSettings(original), s = DNSSwitcher(settings: fake, backupURL: tempFile())
    fake.failAfter = 1
    #expect(throws: DNSError.cancelled) { try s.enable(["1.1.1.1"]) }
    #expect(fake.dns == original)
    #expect(!s.isEnabled)
}

@Test func failedDisableKeepsTheBackup() throws {
    let fake = FakeSettings(original), s = DNSSwitcher(settings: fake, backupURL: tempFile())
    try s.enable(["1.1.1.1"])
    fake.failAfter = 0
    #expect(throws: DNSError.cancelled) { try s.disable() }
    #expect(s.isEnabled)
    try s.disable()
    #expect(fake.dns == original)
}

@Test func manualChangesAreNotOverwritten() throws {
    let fake = FakeSettings(original), s = DNSSwitcher(settings: fake, backupURL: tempFile())
    try s.enable(["1.1.1.1"])
    fake.dns["Wi-Fi"] = ["5.5.5.5"]
    try s.disable()
    #expect(fake.dns == ["Wi-Fi": ["5.5.5.5"], "Ethernet": []])
}

@Test func parsesServicesAndSkipsVPNsAndDisabled() {
    let output = """
    An asterisk (*) denotes that a network service is disabled.
    (1) Wi-Fi
    (Hardware Port: Wi-Fi, Device: en0)

    (2) USB (Office) LAN
    (Hardware Port: AX88179A, Device: en15)

    (3) My VPN
    (Hardware Port: L2TP, Device: )

    (*) Old
    (Hardware Port: Ethernet, Device: en9)
    """
    #expect(SystemNetworkSettings.parseServices(output) == ["Wi-Fi", "USB (Office) LAN"])
}

@Test func shellQuoting() {
    #expect(SystemNetworkSettings.quote("Bob's $(x)") == "'Bob'\\''s $(x)'")
}

/// Read-only: never changes the machine's settings.
@Test func readsRealSettings() throws {
    let system = SystemNetworkSettings()
    for service in try system.services() { _ = try system.dnsServers(of: service) }
}

@Test func endpoints() {
    #expect(DNSEndpoint("1.1.1.1") == .plain("1.1.1.1"))
    #expect(DNSEndpoint("https://dns.example") == .doh(URL(string: "https://dns.example/dns-query")!))
    #expect(DNSEndpoint("https://dns.example/abc?x=1") == .doh(URL(string: "https://dns.example/abc?x=1")!))
    #expect(DNSEndpoint("TLS://Dns.Example") == .dot(host: "dns.example", port: 853))
    #expect(DNSEndpoint("tls://1.1.1.1:8853") == .dot(host: "1.1.1.1", port: 8853))
    #expect(DNSEndpoint("https://dns.example")?.hostToBootstrap == "dns.example")
    #expect(DNSEndpoint("tls://1.1.1.1")?.hostToBootstrap == nil)
    for text in ["1.1.1.1", "https://dns.example/dns-query", "tls://dns.example", "tls://[2620:fe::fe]:8853"] {
        #expect(DNSEndpoint(text)?.description == text)
    }
    for bad in ["dns.example", "http://dns.example", "tls://", "tls://a.b/path", "tls://a.b:99999", "https://u:p@a.b"] {
        #expect(DNSEndpoint(bad) == nil)
    }
}

@Test func malformedPacketsAreRejected() {
    let good = DNSMessage.query(name: "example.com")
    #expect(DNSMessage(good)?.name == "example.com")
    for n in 0..<good.count { #expect(DNSMessage(Array(good[0..<n])) == nil) }
    var loop = good
    loop[12] = 0xC0; loop[13] = 0x0C
    #expect(DNSMessage(loop) == nil)
    for _ in 0..<20_000 { _ = DNSMessage((0..<Int.random(in: 0...80)).map { _ in .random(in: 0...255) }) }
}

@Test func mixedServersAreRejected() {
    let fake = FakeSettings(original)
    let c = DNSController(switcher: DNSSwitcher(settings: fake, backupURL: tempFile()), port: 5391)
    #expect(throws: DNSError.mixedServers) { try c.enable([DNSEndpoint("https://a.b")!, .plain("1.1.1.1")]) }
    #expect(fake.dns == original)
}

/// Needs internet, and system settings stay faked. Many networks block some of these servers, so choose your own:
/// SEPAR_TEST_SERVERS="https://9.9.9.9/dns-query tls://dns.google" swift test
private let testServers = (ProcessInfo.processInfo.environment["SEPAR_TEST_SERVERS"] ?? "")
    .split(separator: " ").map(String.init)

@Test(.enabled(if: !testServers.isEmpty), arguments: testServers)
func encryptedServers(address: String) throws {
    let fake = FakeSettings(original), port = UInt16.random(in: 20000...40000)
    let c = DNSController(switcher: DNSSwitcher(settings: fake, backupURL: tempFile()), port: port)
    try c.enable([DNSEndpoint(address)!])
    #expect(c.isEnabled)
    #expect(fake.dns["Wi-Fi"] == ["127.0.0.1"])
    let local = PlainUpstream(port: port) { ["127.0.0.1"] }
    for name in ["wikipedia.org", "apple.com", "github.com"] {
        let answer = local.resolve(DNSMessage(DNSMessage.query(name: name))!).flatMap(DNSMessage.init)
        #expect((answer?.answerCount ?? 0) > 0)
    }
    try c.disable()
    #expect(fake.dns == original)
}

@Test func unreachableServerChangesNothing() {
    let fake = FakeSettings(original)
    let c = DNSController(switcher: DNSSwitcher(settings: fake, backupURL: tempFile()), port: 5393)
    // Nothing listens on this local port, so the TLS connection is refused.
    #expect(throws: DNSError.serverUnreachable) { try c.enable([DNSEndpoint("https://127.0.0.1:9/dns-query")!]) }
    #expect(fake.dns == original)
    #expect(!c.isEnabled)
}
