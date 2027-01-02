import Foundation
import Testing

@testable import RotaryCore

@Suite("Karabiner button rule")
struct KarabinerButtonRuleTests {
    private func temporaryConfig(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "karabiner-\(UUID().uuidString).json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private let sample = """
        {"global":{"show_in_menu_bar":false},
         "profiles":[
           {"name":"Other","selected":false,"complex_modifications":{"rules":[]}},
           {"name":"Default profile","selected":true,
            "complex_modifications":{"rules":[
              {"description":"Native Union POP Phone: old","manipulators":[{"type":"basic","to":[{"key_code":"p"}]}]},
              {"description":"MX Vertical thumb","manipulators":[]}
            ]}}
         ]}
        """

    @Test("Replaces the existing button rule in the selected profile and keeps the rest")
    func replacesExisting() throws {
        let url = try temporaryConfig(sample)
        let rule = KarabinerButtonRule(configURL: url)
        try rule.write(
            events: [
                .shell("/x/mic.sh"), .wait(milliseconds: 250),
                .key(code: "p", modifiers: ["left_command", "left_option"]),
            ],
            description: "then Wispr Flow (⌥⌘P)")

        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let profiles = root["profiles"] as! [[String: Any]]
        let selected = profiles[1]
        let rules = (selected["complex_modifications"] as! [String: Any])["rules"] as! [[String: Any]]
        #expect(rules.count == 2, "the old rule is replaced, not duplicated")
        #expect(rules[0]["description"] as? String == "Native Union POP Phone: then Wispr Flow (⌥⌘P)")
        #expect(rules[1]["description"] as? String == "MX Vertical thumb")
        #expect((root["global"] as? [String: Any])?["show_in_menu_bar"] as? Bool == false)
        let other = (profiles[0]["complex_modifications"] as! [String: Any])["rules"] as! [[String: Any]]
        #expect(other.isEmpty, "unselected profiles are untouched")

        let events = try rule.currentEvents()!
        #expect(events.count == 3)
        #expect((events[0]["shell_command"] as? String)?.hasSuffix(" & /x/mic.sh") == true)
        #expect(events[1]["hold_down_milliseconds"] as? Int == 250)
        #expect(events[2]["key_code"] as? String == "p")
        #expect(events[2]["modifiers"] as? [String] == ["left_command", "left_option"])
    }

    @Test("Inserts the rule at the top when there is none")
    func insertsWhenMissing() throws {
        let url = try temporaryConfig(
            #"{"profiles":[{"name":"P","selected":true,"complex_modifications":{"rules":[{"description":"Other","manipulators":[]}]}}]}"#
        )
        let rule = KarabinerButtonRule(configURL: url)
        try rule.write(events: [.key(code: "v", modifiers: ["left_command"])], description: "then Example (⌘V)")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let rules =
            ((root["profiles"] as! [[String: Any]])[0]["complex_modifications"] as! [String: Any])["rules"]
            as! [[String: Any]]
        #expect(rules.count == 2)
        #expect((rules[0]["description"] as? String)?.hasPrefix(KarabinerButtonRule.descriptionPrefix) == true)
        let manipulator = (rules[0]["manipulators"] as! [[String: Any]])[0]
        #expect((manipulator["from"] as? [String: Any])?["consumer_key_code"] as? String == "play_or_pause")
        let after = manipulator["to_after_key_up"] as? [[String: Any]]
        #expect((after?.first?["shell_command"] as? String)?.hasSuffix(rule.letGoNotification) == true)
        let condition = (manipulator["conditions"] as! [[String: Any]])[0]
        let identifiers = (condition["identifiers"] as! [[String: Any]])[0]
        #expect(identifiers["vendor_id"] as? Int == PopPhoneIdentifier.vendorID)
        #expect(identifiers["is_consumer"] as? Bool == true)
    }

    @Test("Two shortcuts take turns, and Rotary can start over")
    func turns() throws {
        let url = try temporaryConfig(sample)
        let changes = Changes()
        let rule = KarabinerButtonRule(configURL: url, prefix: "Preview:") { changes.add($0, $1) }
        try rule.write(
            events: [.key(code: "a", modifiers: [])], stopping: [.key(code: "b", modifiers: [])], description: "two")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let selected = (root["profiles"] as! [[String: Any]])[1]
        let rules = (selected["complex_modifications"] as! [String: Any])["rules"] as! [[String: Any]]
        let manipulators = rules[0]["manipulators"] as! [[String: Any]]
        #expect(manipulators.count == 2)

        // Karabiner tries them in order, and the first asks whose turn it is.
        let stop = manipulators[0]["conditions"] as! [[String: Any]]
        #expect(stop.count == 2)
        #expect(stop[1]["type"] as? String == "variable_if")
        #expect(stop[1]["name"] as? String == rule.turn)
        #expect(stop[1]["value"] as? Int == 1)
        #expect((manipulators[1]["conditions"] as! [[String: Any]]).count == 1)
        for (index, (value, key)) in [(0, "b"), (1, "a")].enumerated() {
            let events = manipulators[index]["to"] as! [[String: Any]]
            let set = events[0]["set_variable"] as! [String: Any]
            #expect(set["name"] as? String == rule.turn)
            #expect(set["value"] as? Int == value)
            #expect(
                events[1]["shell_command"] as? String == "/usr/bin/notifyutil -p \(rule.pressNotification)",
                "each press is announced")
            #expect(events[2]["key_code"] as? String == key)
        }

        #expect(changes.all == ["\(rule.turn) 0"], "a new rule begins with a start")
        rule.startOver()
        try rule.remove()
        #expect(changes.all.count == 3)
        #expect(rule.turn != KarabinerButtonRule(configURL: url).turn, "Rotary and its preview don't share one")
    }

    @Test("With no shortcut, a press is still announced, and does nothing else")
    func noShortcut() throws {
        let rule = KarabinerButtonRule(configURL: try temporaryConfig(sample))
        try rule.write(events: [], description: "nothing")
        let events = try rule.currentEvents()!
        #expect(events.count == 1)
        #expect(events[0]["shell_command"] as? String == "/usr/bin/notifyutil -p \(rule.pressNotification)")
    }

    private final class Changes: @unchecked Sendable {
        private(set) var all: [String] = []
        func add(_ name: String, _ value: Int) { all.append("\(name) \(value)") }
    }

    @Test("A key event without modifiers omits the modifiers key")
    func bareKeyJSON() {
        #expect(KarabinerEvent.key(code: "f5", modifiers: []).json.keys.contains("modifiers") == false)
    }

    @Test("Another app's rule goes on top, and leaves the file as it was")
    func temporary() throws {
        let url = try temporaryConfig(sample)
        let before = try Data(contentsOf: url)
        let rule = KarabinerButtonRule(configURL: url, prefix: "Preview:", isTemporary: true)
        try rule.write(events: [.key(code: "p", modifiers: [])], description: "one")
        try rule.write(events: [.key(code: "v", modifiers: [])], description: "two")
        #expect(try descriptions(url) == ["Preview: two", "Native Union POP Phone: old", "MX Vertical thumb"])
        try rule.remove()
        #expect(try Data(contentsOf: url) == before)
        try rule.remove()
        #expect(try Data(contentsOf: url) == before, "nothing left to remove")
    }

    @Test("What somebody else has changed in the meantime stays")
    func keepsOtherChanges() throws {
        let url = try temporaryConfig(sample)
        let mine = KarabinerButtonRule(configURL: url, prefix: "Preview:", isTemporary: true)
        try mine.write(events: [], description: "one")
        try KarabinerButtonRule(configURL: url).write(events: [], description: "new")
        try mine.write(events: [], description: "two")
        try mine.remove()
        #expect(try descriptions(url) == ["Native Union POP Phone: new", "MX Vertical thumb"])
    }

    private func descriptions(_ url: URL) throws -> [String] {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let selected = (root["profiles"] as! [[String: Any]])[1]
        let rules = (selected["complex_modifications"] as! [String: Any])["rules"] as! [[String: Any]]
        return rules.map { $0["description"] as! String }
    }
}
