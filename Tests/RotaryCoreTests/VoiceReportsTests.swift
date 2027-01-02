import Foundation
import Testing
@testable import RotaryCore

struct VoiceReportsTests {
    private let frame: [UInt8] = [16, 16] + Array(0..<70) + [70] + Array(repeating:0,count:9)
    private let request: [UInt8] = [5,0,4,0,18,29,0,152,1]
    private let ack: [UInt8] = [1,0,4,0,19]
    private func record(_ payload: [UInt8], _ kind: UInt8 = 3, _ link: UInt8 = 11, _ continuation: Bool = false) -> Data {
        var b = Data([0,0,0,UInt8(13 + payload.count)])
        b.append(Data(repeating:0,count:8))
        b.append(contentsOf:[kind,link,continuation ? 16:32, UInt8(payload.count),0])
        b.append(contentsOf:payload)
        return b
    }

    @Test func matchedFragmentedReportsOnly() {
        var reader = VoiceRecordReader()
        var output: [Data] = []
        let voice = [85,0,4,0,27,35,0] + frame
        var records = record(voice) + record(request,2) + record(voice) + record(ack)
        records.append(record(Array(voice.prefix(27))))
        records.append(record(voice,3,12))
        records.append(record(Array(voice.dropFirst(27)),3,11,true))
        var damaged = voice
        damaged[79] = 0
        records.append(record(damaged))
        for byte in records {
            #expect(reader.feed(Data([byte])) { output.append($0) })
        }
        #expect(output == [Data(frame)])
        #expect(reader.reports.complete == 1)
    }
    @Test func rejectAmbiguityAndInvalidSizes() {
        var r = VoiceRecordReader()
        #expect(!r.feed(record(request,2) + record(request,2,13)) { _ in })
        var s = VoiceRecordReader()
        #expect(!s.feed(Data(repeating:0,count:13)) { _ in })
        var t = VoiceRecordReader()
        #expect(!t.feed(Data(repeating:255,count:13)) { _ in })
    }
    @Test func sustainedStreamAcrossManyBatches() {
        var reader = VoiceRecordReader()
        var count = 0
        let report = record([85,0,4,0,27,35,0] + frame)
        var batch = Data()
        for _ in 0..<100 { batch.append(report) }
        #expect(reader.feed(record(request,2) + record(ack)) { _ in count += 1 })
        // Six minutes of generated 20 ms frames under one microphone request.
        for _ in 0..<180 {
            #expect(reader.feed(batch) { _ in count += 1 })
        }
        #expect(count == 18000)
        #expect(reader.reports.requestCount == 1)
        #expect(reader.reports.acknowledged)
        #expect(reader.reports.complete == reader.reports.received)
        #expect(!reader.reports.failed)
    }

    @Test func oneRetryOnSameLinkOnly() {
        var reader = VoiceRecordReader()
        let voice = record([85,0,4,0,27,35,0] + frame)
        let start = record(request,2)
        var count = 0
        #expect(reader.reports.requestCount == 0)
        #expect(reader.feed(start + start + voice) { _ in count += 1 })
        #expect(reader.reports.requestCount == 2)
        #expect(!reader.reports.acknowledged)
        #expect(count == 0)
        #expect(reader.feed(record(ack) + voice) { _ in count += 1 })
        #expect(count == 1)
        #expect(reader.reports.acknowledged)
        #expect(!reader.feed(start) { _ in })
        #expect(reader.reports.requestCount == 2)
    }

    @Test func independentHolds() {
        let voice = [85,0,4,0,27,35,0] + frame
        for _ in 0..<3 {
            var r = VoiceRecordReader()
            var count = 0
            #expect(r.feed(record(voice)+record(request,2)+record(ack)+record(voice)) { _ in count += 1 })
            #expect(count == 1)
        }
    }
}
