import Foundation

enum DNSType {
    static let a: UInt16 = 1
    static let opt: UInt16 = 41
}

enum DNSRCode {
    static let serverFailure: UInt8 = 2
    static let nameError: UInt8 = 3
    static let notImplemented: UInt8 = 4
}

/// A bounds-checked view over a DNS packet (RFC 1035). Only what a forwarder needs.
struct DNSMessage {
    struct Record {
        let type: UInt16
        let klass: UInt16
        let ttlOffset: Int
        let rdataOffset: Int
        let rdataLength: Int
    }

    let bytes: [UInt8]
    let name: String
    let type: UInt16
    let klass: UInt16
    let questionEnd: Int
    let answerCount: Int
    let records: [Record]

    var id: UInt16 { Self.u16(bytes, 0) }
    var isResponse: Bool { bytes[2] & 0x80 != 0 }
    var opcode: UInt8 { (bytes[2] >> 3) & 0x0F }
    var isTruncated: Bool { bytes[2] & 0x02 != 0 }
    var rcode: UInt8 { bytes[3] & 0x0F }

    init?(_ bytes: [UInt8]) {
        guard bytes.count >= 12, Self.u16(bytes, 4) == 1 else { return nil }
        guard let (qname, end) = Self.readName(bytes, 12), end + 4 <= bytes.count else { return nil }
        self.bytes = bytes
        name = qname
        type = Self.u16(bytes, end)
        klass = Self.u16(bytes, end + 2)
        questionEnd = end + 4
        answerCount = Int(Self.u16(bytes, 6))

        let total = answerCount + Int(Self.u16(bytes, 8)) + Int(Self.u16(bytes, 10))
        var parsed: [Record] = []
        var offset = questionEnd
        for _ in 0..<total {
            // A truncated packet may legitimately end early.
            guard let (_, next) = Self.readName(bytes, offset), next + 10 <= bytes.count else { break }
            let length = Int(Self.u16(bytes, next + 8))
            guard next + 10 + length <= bytes.count else { break }
            parsed.append(Record(type: Self.u16(bytes, next), klass: Self.u16(bytes, next + 2),
                                 ttlOffset: next + 4, rdataOffset: next + 10, rdataLength: length))
            offset = next + 10 + length
        }
        guard parsed.count == total || bytes[2] & 0x02 != 0 else { return nil }
        records = parsed
    }

    /// Largest UDP response the client accepts (EDNS0), 512 when not announced.
    var udpPayloadLimit: Int {
        guard let opt = records.first(where: { $0.type == DNSType.opt }) else { return 512 }
        return max(512, min(Int(opt.klass), 4096))
    }

    // MARK: Building

    func errorResponse(_ rcode: UInt8) -> [UInt8] { header(rcode: rcode) }

    /// Header + question with TC set, telling the client to retry over TCP.
    func truncated() -> [UInt8] {
        var out = Array(bytes[0..<questionEnd])
        out[2] |= 0x02
        for i in 6..<12 { out[i] = 0 }
        return out
    }

    private func header(rcode: UInt8) -> [UInt8] {
        var out = Array(bytes[0..<questionEnd])
        out[2] = 0x80 | (bytes[2] & 0x79)   // QR, keep opcode and RD
        out[3] = 0x80 | rcode               // RA
        for i in 6..<12 { out[i] = 0 }
        return out
    }

    static func query(name: String, type: UInt16 = DNSType.a, id: UInt16 = .random(in: 0...UInt16.max)) -> [UInt8] {
        var out = pack(id) + [0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in name.split(separator: ".") {
            let l = Array(label.utf8.prefix(63))
            out.append(UInt8(l.count)); out += l
        }
        return out + [0] + pack(type) + pack(1)
    }

    static func setID(_ id: UInt16, in bytes: inout [UInt8]) {
        bytes[0] = UInt8(id >> 8); bytes[1] = UInt8(id & 0xFF)
    }

    static func pack(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
    static func u16(_ b: [UInt8], _ o: Int) -> UInt16 { UInt16(b[o]) << 8 | UInt16(b[o + 1]) }

    /// Reads a possibly compressed name. Pointers must go strictly backwards, so loops are impossible.
    static func readName(_ b: [UInt8], _ start: Int) -> (String, Int)? {
        var labels: [String] = []
        var offset = start, end: Int?, lowest = start, length = 0
        while true {
            guard offset < b.count else { return nil }
            let n = Int(b[offset])
            if n == 0 { return (labels.joined(separator: "."), end ?? offset + 1) }
            if n & 0xC0 == 0xC0 {
                guard offset + 1 < b.count else { return nil }
                let target = (n & 0x3F) << 8 | Int(b[offset + 1])
                guard target < lowest else { return nil }
                if end == nil { end = offset + 2 }
                lowest = target; offset = target
                continue
            }
            guard n & 0xC0 == 0, offset + 1 + n <= b.count else { return nil }
            length += n + 1
            guard length <= 255 else { return nil }
            var label = ""
            for c in b[(offset + 1)..<(offset + 1 + n)] {
                switch c {
                case 0x41...0x5A: label.unicodeScalars.append(Unicode.Scalar(c + 32))
                case 0x21...0x7E where c != 0x2E: label.unicodeScalars.append(Unicode.Scalar(c))
                default: label += String(format: "\\%03d", c)
                }
            }
            labels.append(label)
            offset += n + 1
        }
    }
}
