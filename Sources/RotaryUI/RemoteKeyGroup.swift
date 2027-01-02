// Physical key positions from HIToolbox/Events.h. Output follows the current layout.
struct RemoteKeyGroup: Sendable {
    let name: String
    let keys: [(code: UInt16, name: String)]

    init(_ name: String, _ keys: [(UInt16, String)]) {
        self.name = name
        self.keys = keys
    }

    static let functionCodes: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    static let groups = [
        RemoteKeyGroup(
            "Common",
            [
                (49, "Space"), (36, "Return"), (48, "Tab"), (53, "Escape"), (51, "Delete"),
                (117, "Forward Delete"), (114, "Help"), (110, "Context Menu"),
            ]),
        RemoteKeyGroup(
            "Navigation",
            [
                (123, "← Left"), (124, "→ Right"), (126, "↑ Up"), (125, "↓ Down"),
                (115, "Home"), (119, "End"), (116, "Page Up"), (121, "Page Down"),
            ]),
        RemoteKeyGroup(
            "Letters",
            Array(
                zip(
                    [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6],
                    "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)))),
        RemoteKeyGroup("Numbers", Array(zip([29, 18, 19, 20, 21, 23, 22, 26, 28, 25], (0...9).map(String.init)))),
        RemoteKeyGroup(
            "Punctuation",
            [
                (50, "`"), (27, "-"), (24, "="), (33, "["), (30, "]"), (42, "\\"), (41, ";"),
                (39, "'"), (43, ","), (47, "."), (44, "/"),
            ]),
        RemoteKeyGroup(
            "Function keys",
            Array(
                zip(
                    functionCodes,
                    (1...20).map { "F\($0)" }))),
        RemoteKeyGroup(
            "Keypad",
            [
                (82, "Pad 0"), (83, "Pad 1"), (84, "Pad 2"), (85, "Pad 3"), (86, "Pad 4"),
                (87, "Pad 5"), (88, "Pad 6"), (89, "Pad 7"), (91, "Pad 8"), (92, "Pad 9"),
                (65, "Pad ."), (67, "Pad ×"), (69, "Pad +"), (71, "Pad Clear"), (75, "Pad ÷"),
                (76, "Pad Enter"), (78, "Pad −"), (81, "Pad ="),
            ]),
        RemoteKeyGroup(
            "Modifiers",
            [
                (55, "Command"), (54, "Right Command"), (56, "Shift"), (60, "Right Shift"),
                (58, "Option"), (61, "Right Option"), (59, "Control"), (62, "Right Control"),
                (57, "Caps Lock"), (63, "Fn"),
            ]),
        RemoteKeyGroup("Volume", [(72, "Volume up"), (73, "Volume down"), (74, "Mute")]),
        RemoteKeyGroup(
            "International",
            [
                (10, "ISO §"), (93, "JIS ¥"), (94, "JIS _"), (95, "JIS Pad ,"),
                (102, "JIS Eisu"), (104, "JIS Kana"),
            ]),
    ]
    static let names = Dictionary(uniqueKeysWithValues: groups.flatMap { $0.keys.map { ($0.code, $0.name) } })
}
