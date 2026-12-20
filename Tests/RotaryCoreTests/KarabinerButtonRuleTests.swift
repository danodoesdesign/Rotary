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
        #expect(events[0]["shell_command"] as? String == "/x/mic.sh")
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
        let condition = (manipulator["conditions"] as! [[String: Any]])[0]
        let identifiers = (condition["identifiers"] as! [[String: Any]])[0]
        #expect(identifiers["vendor_id"] as? Int == PopPhoneIdentifier.vendorID)
        #expect(identifiers["is_consumer"] as? Bool == true)
    }

    @Test("A key event without modifiers omits the modifiers key")
    func bareKeyJSON() {
        #expect(KarabinerEvent.key(code: "f5", modifiers: []).json.keys.contains("modifiers") == false)
    }
}
