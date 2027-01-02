import RotaryCore

/// One thing the guided test showed, in plain words.
struct TingTestFinding: Equatable, Identifiable, Sendable {
    enum Kind: Sendable {
        case good, bad, note
    }

    var kind: Kind
    var title: String
    var detail: String

    var id: String { title }
}

extension TingTestResult {
    var findings: [TingTestFinding] {
        guard let adapter else {
            return [
                TingTestFinding(
                    kind: .bad, title: "Your Mac saw nothing new",
                    detail: "Try another port or another adapter, then run the test again.")
            ]
        }
        let found = found(adapter)
        if adapter.inputChannels == 0 {
            return [
                found,
                TingTestFinding(
                    kind: .bad, title: "This adapter can’t hear the Ting",
                    detail: "It only plays sound. Use one with a microphone socket."),
            ]
        }
        if couldNotOpen {
            return [
                found,
                TingTestFinding(
                    kind: .bad, title: "Your Mac couldn’t open the adapter",
                    detail: "Take it out, put it back and run the test again."),
            ]
        }
        let talking = records.filter { $0.step == "hello" || $0.step.hasPrefix("effect-") }
        if !talking.isEmpty, talking.allSatisfy({ $0.rise < 12 }) {
            return [
                found,
                TingTestFinding(
                    kind: .bad, title: "Nothing came through while you talked",
                    detail: "Check that the Ting is on. If it is, the adapter’s socket may be made for\u{a0}headsets: "
                        + "try one with a socket just for a microphone."),
            ] + [leaving].compactMap(\.self)
        }
        return [found] + [hellos, effects, mistakes, leaving].compactMap(\.self)
    }

    private func found(_ adapter: AudioDevice) -> TingTestFinding {
        let isKnown = TingAdapter.find(in: [adapter]) != nil
        return TingTestFinding(
            kind: isKnown ? .good : .note, title: "Your Mac sees “\(adapter.name)”",
            detail: isKnown
                ? "Rotary finds this adapter by itself."
                : "Rotary doesn’t know this one yet. Pick it in Settings, under Ting adapter.")
    }

    private var hellos: TingTestFinding? {
        guard let hello = record("hello") else { return nil }
        if hello.squeezes >= 3 {
            return TingTestFinding(
                kind: .good, title: "Rotary heard all three hellos",
                detail: "Squeezing and talking connects your Ting.")
        }
        return TingTestFinding(
            kind: .bad, title: "Rotary heard \(hello.squeezes) of 3 hellos",
            detail: hello.rise < 25
                ? "They were faint. Turn up the small wheel under the Ting’s lower lid, then run the test again."
                : "They were loud enough, so its rules need work. The results show what it heard.")
    }

    private var effects: TingTestFinding? {
        let tried = records.filter { $0.step.hasPrefix("effect-") }
        guard !tried.isEmpty else { return nil }
        let heard = tried.count { $0.squeezes > 0 }
        return TingTestFinding(
            kind: heard == tried.count ? .good : .bad,
            title: "It heard \(heard) of \(tried.count) other effects",
            detail: heard == tried.count
                ? "The effect you’re on makes no difference." : "Echoes may need longer to die away.")
    }

    /// Squeezes heard while nobody was squeezing, plugging in included.
    private var mistakes: TingTestFinding? {
        let still = records.filter { record in
            record.step.hasPrefix("empty-") || record.step.hasPrefix("ting-") || record.step == "asleep"
        }
        guard !still.isEmpty else { return nil }
        let count = still.reduce(0) { $0 + $1.squeezes + $1.earlierSqueezes }
        return count == 0
            ? TingTestFinding(
                kind: .good, title: "Nothing else passed for a squeeze",
                detail: "Silence and plugging in were never mistaken for one.")
            : TingTestFinding(
                kind: .bad, title: "Other sounds passed for a squeeze: \(count)",
                detail: "Unless you squeezed it while plugging it in, Rotary would have connected by mistake.")
    }

    /// Whether unplugging the Ting alone would be noticed.
    private var leaving: TingTestFinding? {
        if appearsWithTing {
            return TingTestFinding(
                kind: .good, title: "The adapter comes and goes with the Ting",
                detail: "Your Mac only sees it while the Ting is in, so Rotary will notice you unplugging it.")
        }
        if isSeenByMac {
            return TingTestFinding(
                kind: .note, title: "Your Mac sees the Ting go in and out",
                detail: "What it says about the adapter changed every time. Rotary should use that, not the sound.")
        }
        guard check != nil else {
            return TingTestFinding(
                kind: .note, title: "Unplugging wasn’t tested",
                detail: "That takes at least three recordings with the Ting out and three with it in.")
        }
        return tellsEmptyApart
            ? TingTestFinding(
                kind: .good, title: "An empty adapter sounds different",
                detail: "Rotary can notice you pulling the Ting out while its menu is open.")
            : TingTestFinding(
                kind: .bad, title: "An empty adapter sounds much the same",
                detail: "Rotary can’t notice you pulling the Ting out. Take the adapter out too, "
                    + "or\u{a0}choose It’s\u{a0}unplugged.")
    }
}
