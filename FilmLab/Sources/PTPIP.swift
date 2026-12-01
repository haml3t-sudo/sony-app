import Foundation
import Network

// PTP/IP (ISO 15740 over TCP, port 15740) building blocks used to talk to the
// Sony a6700 in "PC Remote" mode. The camera is the responder; the iPad is the initiator.

enum PTPError: Error, CustomStringConvertible {
    case timeout(String)
    case closed
    case notFound
    case initFail(UInt32)
    case protocolError(String)
    case response(UInt16, String)

    var description: String {
        switch self {
        case .timeout(let w): return "Zaman aşımı (\(w))"
        case .closed: return "Bağlantı kapandı"
        case .notFound: return "Kamera bulunamadı"
        case .initFail(let r): return "Kamera bağlantıyı reddetti (kod \(r)). PC Remote açık mı, telefon bağlı mı?"
        case .protocolError(let s): return "Protokol hatası: \(s)"
        case .response(let c, let op): return String(format: "%@ yanıtı 0x%04X", op, c)
        }
    }
}

enum PTPIPPacket {
    static let initCommandRequest: UInt32 = 1
    static let initCommandAck: UInt32 = 2
    static let initEventRequest: UInt32 = 3
    static let initEventAck: UInt32 = 4
    static let initFail: UInt32 = 5
    static let operationRequest: UInt32 = 6
    static let operationResponse: UInt32 = 7
    static let event: UInt32 = 8
    static let startData: UInt32 = 9
    static let data: UInt32 = 10
    static let cancel: UInt32 = 11
    static let endData: UInt32 = 12
    static let probeRequest: UInt32 = 13
    static let probeResponse: UInt32 = 14

    static func make(_ type: UInt32, _ payload: Data = Data()) -> Data {
        var w = ByteWriter()
        w.u32(UInt32(8 + payload.count)); w.u32(type)
        w.data.append(payload)
        return w.data
    }
}

enum PTPCode {
    static let ok: UInt16 = 0x2001
    static let sessionAlreadyOpen: UInt16 = 0x201E
    // operations
    static let getDeviceInfo: UInt16 = 0x1001
    static let openSession: UInt16 = 0x1002
    static let closeSession: UInt16 = 0x1003
    static let getStorageIDs: UInt16 = 0x1004
    static let getObjectHandles: UInt16 = 0x1007
    static let getThumb: UInt16 = 0x100A
    static let sonyOpenContentsSession: UInt16 = 0x9210
    static let sonyContentsTransferMode: UInt16 = 0x9212
    static let storeNotAvailable: UInt16 = 0x2013
    static let getObjectInfo: UInt16 = 0x1008
    static let getObject: UInt16 = 0x1009
    // Sony SDIO extensions (same codes libgphoto2 uses for Sony "PC Remote")
    static let sonySDIOConnect: UInt16 = 0x9201
    static let sonyGetExtDeviceInfo: UInt16 = 0x9202
    static let sonyGetAllDevicePropData: UInt16 = 0x9209
    // events
    static let evObjectAdded: UInt16 = 0x4002
    static let evCaptureComplete: UInt16 = 0x400D
    static let evSonyObjectAdded: UInt16 = 0xC201
    static let evSonyObjectRemoved: UInt16 = 0xC202
    static let evSonyPropertyChanged: UInt16 = 0xC203
    // Sony: handle of "the image just shot" and the pending-object counter property
    static let sonyShotHandle: UInt32 = 0xFFFF_C001
    static let sonyObjectInMemory: UInt16 = 0xD215
    static let formatJPEG: UInt16 = 0x3801
}

/// Counts are supplied by the camera. Never allocate from an unchecked wire value.
func parsePTPIdentifiers(_ data: Data) throws -> [UInt32] {
    var reader = ByteReader(data)
    let count = Int(try reader.u32())
    guard count == reader.remaining / 4, reader.remaining % 4 == 0, count <= 100_000 else {
        throw PTPError.protocolError("geçersiz kart öğesi listesi")
    }
    return try (0..<count).map { _ in try reader.u32() }
}

struct ByteWriter {
    var data = Data()
    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
    mutating func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
    mutating func u64(_ v: UInt64) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 8)) }
    /// UTF-16LE, NUL terminated (PTP/IP friendly name)
    mutating func utf16z(_ s: String) { for c in s.utf16 { u16(c) }; u16(0) }
}

struct ByteReader {
    let data: Data
    private(set) var pos: Int
    init(_ d: Data) { data = d; pos = d.startIndex }

    var remaining: Int { return data.endIndex - pos }

    private mutating func take(_ n: Int) throws -> Data {
        guard n >= 0, remaining >= n else { throw PTPError.protocolError("kısa veri") }
        let d = data.subdata(in: pos..<(pos + n)); pos += n; return d
    }
    mutating func u8() throws -> UInt8 { return try take(1)[0] }
    mutating func u16() throws -> UInt16 { let d = try take(2); return UInt16(d[d.startIndex]) | UInt16(d[d.startIndex + 1]) << 8 }
    mutating func u32() throws -> UInt32 { let a = UInt32(try u16()), b = UInt32(try u16()); return a | b << 16 }
    mutating func u64() throws -> UInt64 { let a = UInt64(try u32()), b = UInt64(try u32()); return a | b << 32 }
    mutating func skip(_ n: Int) throws { _ = try take(n) }

    /// PTP string: u8 char count (incl. NUL) + UTF-16LE
    mutating func ptpString() throws -> String {
        let n = Int(try u8())
        if n == 0 { return "" }
        var units: [UInt16] = []
        for _ in 0..<n { units.append(try u16()) }
        while units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func u16Array() throws -> [UInt16] {
        let n = Int(try u32())
        guard n < 100_000 else { throw PTPError.protocolError("dizi boyu") }
        var a: [UInt16] = []; a.reserveCapacity(n)
        for _ in 0..<n { a.append(try u16()) }
        return a
    }

    /// Reads one PTP value of `type`. Integers are returned (sign ignored); arrays/strings are skipped → nil.
    mutating func value(_ type: UInt16) throws -> UInt64? {
        switch type {
        case 0x0001, 0x0002: return UInt64(try u8())
        case 0x0003, 0x0004: return UInt64(try u16())
        case 0x0005, 0x0006: return UInt64(try u32())
        case 0x0007, 0x0008: return try u64()
        case 0x0009, 0x000A: try skip(16); return nil
        case 0xFFFF: _ = try ptpString(); return nil
        case 0x4001...0x400A:
            let size: Int
            switch type & 0xFF {
            case 1, 2: size = 1
            case 3, 4: size = 2
            case 5, 6: size = 4
            case 7, 8: size = 8
            default: size = 16
            }
            let n = Int(try u32())
            try skip(n * size); return nil
        default: throw PTPError.protocolError(String(format: "bilinmeyen tip 0x%04X", type))
        }
    }
}

struct PTPDeviceInfo {
    var vendorExtension: UInt32 = 0
    var operations: [UInt16] = []
    var events: [UInt16] = []
    var manufacturer = ""
    var model = ""
    var serial = ""

    static func parse(_ d: Data) throws -> PTPDeviceInfo {
        var r = ByteReader(d), i = PTPDeviceInfo()
        _ = try r.u16()                      // standard version
        i.vendorExtension = try r.u32()
        _ = try r.u16()                      // vendor ext version
        _ = try r.ptpString()                // vendor ext desc
        _ = try r.u16()                      // functional mode
        i.operations = try r.u16Array()
        i.events = try r.u16Array()
        _ = try r.u16Array()                 // device properties
        _ = try r.u16Array()                 // capture formats
        _ = try r.u16Array()                 // image formats
        i.manufacturer = try r.ptpString()
        i.model = try r.ptpString()
        _ = try r.ptpString()                // device version
        i.serial = (try? r.ptpString()) ?? ""
        return i
    }
}

struct PTPObjectInfo {
    var format: UInt16 = 0
    var size: UInt32 = 0
    var width: UInt32 = 0
    var height: UInt32 = 0
    var filename = ""

    static func parse(_ d: Data) throws -> PTPObjectInfo {
        var r = ByteReader(d), o = PTPObjectInfo()
        _ = try r.u32()          // storage id
        o.format = try r.u16()
        _ = try r.u16()          // protection
        o.size = try r.u32()
        _ = try r.u16()          // thumb format
        _ = try r.u32()          // thumb size
        _ = try r.u32(); _ = try r.u32()   // thumb w/h
        o.width = try r.u32(); o.height = try r.u32()
        _ = try r.u32()          // bit depth
        _ = try r.u32()          // parent
        _ = try r.u16()          // association type
        _ = try r.u32()          // association desc
        _ = try r.u32()          // sequence number
        o.filename = try r.ptpString()
        return o
    }
}

enum SonyProps {
    /// Finds the current value of `code` in a 0x9209 (GetAllExtDevicePropInfo) payload.
    /// Tries the classic layout first, then the newer one with a second enumeration list.
    static func currentValue(of code: UInt16, in d: Data) -> UInt64? {
        for dualEnum in [false, true] {
            if let v = try? scan(code, d, dualEnum: dualEnum) { return v }
        }
        return nil
    }

    private static func scan(_ code: UInt16, _ d: Data, dualEnum: Bool) throws -> UInt64? {
        var r = ByteReader(d)
        let count = Int(try r.u64())
        guard count < 5000 else { throw PTPError.protocolError("prop sayısı") }
        for _ in 0..<count {
            let c = try r.u16(), type = try r.u16()
            _ = try r.u8(); _ = try r.u8()          // get/set, enabled
            _ = try r.value(type)                    // factory default
            let cur = try r.value(type)
            let form = try r.u8()
            switch form {
            case 0: break
            case 1: _ = try r.value(type); _ = try r.value(type); _ = try r.value(type)
            case 2:
                let lists = dualEnum ? 2 : 1
                for _ in 0..<lists {
                    let n = Int(try r.u16())
                    for _ in 0..<n { _ = try r.value(type) }
                }
            default: throw PTPError.protocolError("form \(form)")
            }
            if c == code { return cur }
        }
        throw PTPError.protocolError("prop yok")
    }
}

/// Synchronous TCP socket on top of NWConnection (iOS 12+). Call only from a background thread.
final class BlockingSocket {
    private let conn: NWConnection
    private let q: DispatchQueue
    private var buffer = Data()
    private var closed = false

    init(host: String, port: UInt16, requireWiFi: Bool) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 4
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 4
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        let params = NWParameters(tls: nil, tcp: tcp)
        if requireWiFi { params.requiredInterfaceType = .wifi }
        conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: params)
        q = DispatchQueue(label: "ptpip.socket")
    }

    func open(timeout: TimeInterval) throws {
        let sem = DispatchSemaphore(value: 0)
        var err: Error?
        var fired = false
        conn.stateUpdateHandler = { st in
            switch st {
            case .ready: if !fired { fired = true; sem.signal() }
            case .failed(let e), .waiting(let e): if !fired { fired = true; err = e; sem.signal() }
            default: break
            }
        }
        conn.start(queue: q)
        if sem.wait(timeout: .now() + timeout) == .timedOut { close(); throw PTPError.timeout("bağlantı") }
        if let e = err { close(); throw e }
    }

    func close() {
        if closed { return }
        closed = true
        conn.cancel()
    }

    func send(_ d: Data, timeout: TimeInterval = 10) throws {
        let sem = DispatchSemaphore(value: 0)
        var err: Error?
        conn.send(content: d, completion: .contentProcessed { e in err = e; sem.signal() })
        if sem.wait(timeout: .now() + timeout) == .timedOut { close(); throw PTPError.timeout("gönderim") }
        if let e = err { close(); throw e }
    }

    func read(_ n: Int, timeout: TimeInterval) throws -> Data {
        while buffer.count < n {
            if closed { throw PTPError.closed }
            let sem = DispatchSemaphore(value: 0)
            var chunk: Data?
            var finished = false
            var err: Error?
            conn.receive(minimumIncompleteLength: 1, maximumLength: max(65536, n - buffer.count)) { d, _, done, e in
                chunk = d; finished = done; err = e; sem.signal()
            }
            if sem.wait(timeout: .now() + timeout) == .timedOut { close(); throw PTPError.timeout("okuma") }
            if let c = chunk, !c.isEmpty { buffer.append(c) }
            if let e = err { close(); throw e }
            if finished && buffer.count < n { close(); throw PTPError.closed }
        }
        let out = buffer.prefix(n)
        buffer.removeFirst(n)
        return Data(out)
    }

    /// Reads one PTP/IP packet → (type, payload)
    func readPacket(timeout: TimeInterval) throws -> (UInt32, Data) {
        var h = ByteReader(try read(8, timeout: timeout))
        let len = Int(try h.u32()), type = try h.u32()
        guard len >= 8, len < 64 * 1024 * 1024 else { throw PTPError.protocolError("paket boyu \(len)") }
        return (type, len > 8 ? try read(len - 8, timeout: timeout) : Data())
    }
}
