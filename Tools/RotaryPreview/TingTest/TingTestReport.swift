import Foundation
import RotaryCore

/// Writes the guided test's results where they can be read again: a page in
/// plain words, the numbers behind it, and the sound if it was kept.
struct TingTestReport {
    let result: TingTestResult

    /// The page, as Markdown.
    var page: String {
        var lines = ["# Ting test, \(result.date.formatted(date: .long, time: .shortened))", ""]
        if result.isPretend { lines += ["**This was made-up sound, not a real Ting.**", ""] }
        lines += result.findings.map { finding in
            "- \(Self.word(for: finding.kind)): **\(finding.title).** \(finding.detail)"
        }
        lines += devices + silence + steps
        let explanation =
            "Levels are in dBFS: 0 is the loudest there is, and -90 is next to silent. "
            + "`results.json` has all the numbers, and `Sound` the recordings if you kept them."
        lines += ["", explanation, ""]
        return lines.joined(separator: "\n")
    }

    private static func word(for kind: TingTestFinding.Kind) -> String {
        switch kind {
        case .good: "Works"
        case .bad: "Problem"
        case .note: "Note"
        }
    }

    /// What the Mac had gained by the end of each step.
    private var devices: [String] {
        guard !result.seen.isEmpty else { return [] }
        var last: [AudioDevice]?
        return ["", "## What the Mac saw", ""]
            + result.seen.map { sighting in
                defer { last = sighting.descriptions }
                let devices = sighting.devices.map(Self.describe).joined(separator: "; ")
                let seen = last == sighting.descriptions ? "the same" : devices.isEmpty ? "nothing new" : devices
                return "- \(sighting.title): \(seen)"
            }
    }

    private var silence: [String] {
        guard let check = result.check else { return [] }
        let right = result.readings.count(where: \.isRight)
        let unsure = result.readings.count { $0.reading == .unsure }
        return [
            "", "## Empty or plugged in", "",
            "- How far apart they sound: \(Self.number(check.separation, 1)) (6 or more is enough)",
            "- Each recording, read by a check that hadn’t heard it: \(right) right, "
                + "\(result.readings.count - right - unsure) wrong, \(unsure) unsure",
        ] + (result.asleep.map { ["- With the Ting asleep it read as: \(Self.name($0))"] } ?? [])
    }

    private var steps: [String] {
        guard !result.records.isEmpty else { return [] }
        let rows = result.records.map { record in
            let earlier = record.earlierSqueezes > 0 ? ", and \(record.earlierSqueezes) before" : ""
            let cells = [
                record.title, Self.level(record.restingLevel), Self.level(record.loudest),
                "\(record.squeezes)\(earlier)", "\(record.prints.count)",
            ]
            return "| " + cells.joined(separator: " | ") + " |"
        }
        return [
            "", "## Each step", "",
            "| Step | Rests at | Loudest | Squeezes heard | Quiet seconds |",
            "| --- | --- | --- | --- | --- |",
        ] + rows
    }

    func save(in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(page.utf8).write(to: folder.appending(path: "report.md"))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        try encoder.encode(result).write(to: folder.appending(path: "results.json"))
    }

    // MARK: Words

    static func describe(_ device: AudioDevice) -> String {
        var parts = [
            "\(device.name) (`\(device.model)`)", "\(device.inputChannels) in", "\(device.outputChannels) out",
            "\(Int(device.sampleRate)) Hz",
        ]
        if let volume = device.inputVolume { parts.append("input volume \(Int((volume * 100).rounded()))%") }
        if let isConnected = device.isJackConnected { parts.append(isConnected ? "socket in use" : "socket empty") }
        return parts.joined(separator: ", ")
    }

    private static func name(_ reading: RestingCheck.Reading) -> String {
        switch reading {
        case .empty: "empty"
        case .pluggedIn: "plugged in"
        case .unsure: "unsure"
        }
    }

    private static func level(_ level: Float?) -> String {
        level.map { "\(number(Double($0), 0)) dB" } ?? "nothing heard"
    }

    private static func number(_ value: Double, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
    }
}
