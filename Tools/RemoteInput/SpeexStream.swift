final class SpeexStream {
    private let decoder: OpaquePointer
    init?() {
        guard let handle = open_meter() else { return nil }
        decoder = handle
    }
    deinit { close_meter(decoder) }
    func decode(_ report: [UInt8]) -> [Int16]? {
        guard report.count == 82, report[0] == 0x10, report[72] == 70, report[73] == 0 else { return nil }
        var frame = [Int16](repeating:0,count:320)
        var rms = 0.0
        let n = report.withUnsafeBufferPointer { bytes in
            decode_frame(decoder, bytes.baseAddress!+2, 70, &rms, &frame)
        }
        return n == 320 ? frame : nil
    }
}
