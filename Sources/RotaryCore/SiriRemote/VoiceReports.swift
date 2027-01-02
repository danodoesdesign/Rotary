import Foundation

/// PacketLogger records for one A1513 press. Forward only complete, acknowledged
/// voice notifications on the link that received the microphone request.
struct VoiceReports {
    private var link: Int?
    // Counts only accepted requests. Never expose link identifiers or payloads.
    var requestCount: Int { link == nil ? 0 : (retried ? 2 : 1) }
    private(set) var acknowledged = false
    private var retried = false
    private var fragment: [UInt8] = []
    private(set) var failed = false
    private(set) var received = 0
    private(set) var complete = 0

    mutating func accept(_ kind: UInt8, _ data: [UInt8]) -> Data? {
        guard !failed, (kind == 2 || kind == 3), data.count >= 4 else { return nil }
        func word(_ i: Int) -> Int { Int(data[i]) | (Int(data[i+1]) << 8) }
        let id = word(0) & 4095, flag = (word(0) >> 12) & 3, size = word(2)
        if kind == 2 {
            if (flag == 0 || flag == 2), size == 9, data.count == 13,
               word(4) == 5, word(6) == 4, (data[8] == 0x12 || data[8] == 0x52),
               word(9) == 29, word(11) == 0x0198 {
                // Permit one repeated start on this exact connection. Its
                // first notification may race our retry across XPC.
                if let link {
                    guard link == id, !retried else { failed = true; return nil }
                    retried = true
                } else {
                    link = id
                }
                acknowledged = acknowledged || data[8] == 0x52
            }
            return nil
        }
        guard id == link else { return nil }
        guard size == data.count - 4, size > 0 else { fragment.removeAll(); return nil }
        var start = 4
        if flag == 1 {
            guard !fragment.isEmpty else { return nil }
        } else {
            fragment.removeAll()
            guard flag == 0 || flag == 2, size >= 5, word(6) == 4 else { return nil }
            if !acknowledged, data[8] == 0x13, word(4) == 1 {
                acknowledged = true
                return nil
            }
            guard acknowledged, size > 7, word(4) == 85, (data[8] == 27 || data[8] == 29),
                  word(9) == 35 else { return nil }
            received += 1
            start = 11
        }
        guard fragment.count + data.count - start <= 82 else { fragment.removeAll(); return nil }
        fragment.append(contentsOf: data[start...])
        guard fragment.count == 82 else { return nil }
        defer { fragment.removeAll() }
        guard fragment[0] == 16, fragment[72] == 70, fragment[73] == 0 else { return nil }
        complete += 1
        return Data(fragment)
    }
}

struct VoiceRecordReader {
    private var buffer: [UInt8] = []
    private(set) var reports = VoiceReports()
    mutating func feed(_ bytes: Data, receive: (Data) -> Void) -> Bool {
        guard bytes.count <= 65536 else { return false }
        buffer.append(contentsOf: bytes)
        var index = 0
        while buffer.count - index >= 13 {
            var size = 0
            for i in index..<index+4 { size = (size << 8) | Int(buffer[i]) }
            guard (9...65544).contains(size) else { return false }
            let end = index + 4 + size
            guard end <= buffer.count else { break }
            let kind = buffer[index+12]
            if kind == 2 || kind == 3 {
                if let frame = reports.accept(kind, Array(buffer[(index+13)..<end])) { receive(frame) }
                if reports.failed { return false }
            }
            index = end
        }
        if index > 0 { buffer.removeFirst(index) }
        return true
    }
}
