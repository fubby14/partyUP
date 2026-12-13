import XCTest
@testable import PartyUp

final class MonsterMarkdownTests: XCTestCase {
    private let minimal = """
    ---
    format: party-up/1
    id: local/rain-moth
    name: Rain Moth
    cr: "1/2"
    hp: 6
    ac: 12
    ---
    """

    func testBellHoundExampleFile() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/bell-hound.md")
        let file = try String(contentsOf: url, encoding: .utf8)
        let hound = try MonsterMarkdown.parse(file)
        XCTAssertEqual(hound.id, "lantern-wood/bell-hound")
        XCTAssertEqual(hound.name, "Bell Hound")
        XCTAssertEqual(hound.cr8, 4)
        XCTAssertEqual(hound.hp, 22)
        XCTAssertEqual(hound.ac, 13)
        XCTAssertEqual(hound.initiative, 2)
        XCTAssertEqual(hound.tags, ["forest", "fey"])
        XCTAssertEqual(hound.abilities, [10, 14, 12, 8, 14, 11])
        XCTAssertEqual(hound.details.count, 2)
        XCTAssertEqual(hound.traits.first?.name, "Follow the Sound")
        XCTAssertEqual(hound.actions.first?.name, "Glass Bark")
        XCTAssertTrue(try XCTUnwrap(hound.spells.first).text.contains("\n\n"))
        let exported = try MonsterMarkdown.encode(hound)
        XCTAssertEqual(try MonsterMarkdown.parse(exported), hound)
        XCTAssertEqual(try MonsterMarkdown.parse("\u{FEFF}" + file.replacingOccurrences(of: "\n", with: "\r\n")), hound)
    }

    func testDefaults() throws {
        let moth = try MonsterMarkdown.parse(minimal)
        XCTAssertEqual(moth.page, 0)
        XCTAssertEqual(moth.speed, "30 ft.")
        XCTAssertEqual(moth.kind, "Creature")
        XCTAssertEqual(moth.abilities, Array(repeating: 10, count: 6))
        XCTAssertEqual(moth.initiative, 0)
        XCTAssertNil(moth.tags)
        XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(moth)), moth)
        let noTags = minimal.replacingOccurrences(of: "hp: 6", with: "hp: 6\ntags: []")
        XCTAssertEqual(try MonsterMarkdown.parse(noTags), moth)
    }

    func testTextAndExactEighthsRoundTrip() throws {
        let body = "  First  \n\n  # literal\n<em>**not rendered**</em> [link](file:///example)\nLast  "
        for cr8 in [0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 40, 1599, 1600] {
            let m = Monster(id: "moth-2", name: "“Fog” #3: \"blue\" \\ ✶", kind: "Fey", cr8: cr8, ac: 0, hp: 1,
                            initiative: -4, speed: "Fly 10 ft.", abilities: [1, 30, 5, 20, 11, 4], details: [], traits: [],
                            actions: [Entry(name: "Echo #1", text: body)], spells: [], page: 0,
                            tags: ["fog, rain", "blue \"fey\"", "桜"])
            XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(m)), m)
        }
    }

    func testInvalidMetadataHasHelpfulErrors() {
        let invalid: [(String, String, String)] = [
            ("party-up/1", "party-up/2", "format"),
            ("hp: 6", "hp: 0", "hp"),
            ("hp: 6", "hp: 5\nhp: 7", "Line 7"),
            ("hp: 6", "extra: 9", "extra"),
            ("hp: 6", "hp: 5\ntags: [forest,,fey]", "tags"),
            ("hp: 6", "hp: 5\nabilities: [10, 20]", "abilities"),
            ("hp: 6", "hp: 5\ninitiative_bonus: +100", "initiative_bonus"),
            ("ac: 12", "", "ac"),
            ("ac: 12", "ac: -1", "Line 7"),
            ("1/2", "1/3", "cr"),
            ("1/2", "0.49999", "cr"),
            ("1/2", "999999999999999999999999999/8", "cr"),
            ("local/rain-moth", "../moth", "id"),
            ("local/rain-moth", "local//moth", "id"),
            ("local/rain-moth", "local/moth.exe", "id"),
            ("Rain Moth", "\"Rain", "name")
        ]
        for (from, to, message) in invalid {
            XCTAssertThrowsError(try MonsterMarkdown.parse(minimal.replacingOccurrences(of: from, with: to))) {
                XCTAssertTrue($0.localizedDescription.contains(message), "\(to) gave \($0.localizedDescription)")
            }
        }
    }

    func testUnknownOrMisplacedBodyTextNeverSilentlyDisappears() {
        for body in ["## Attacks", "unattached prose", "### Name\nOrphan", "## Actions\nmissing title",
                     "## Traits\n## Traits", "## Actions\n### Empty", "## Details\n### A\nHello\n---\nname: More"] {
            XCTAssertThrowsError(try MonsterMarkdown.parse(minimal + "\n" + body), body)
        }
        XCTAssertThrowsError(try MonsterMarkdown.parse(String(repeating: "x", count: MonsterMarkdown.maxBytes + 1)))
    }

    func testFormValidationProtectsAgainstAccidentalDataLoss() {
        for (page, text) in [(1, "SRD entry"), (0, "Opening\n### Second\nBody"), (0, "After\n"), (0, "")] {
            let m = Monster(id: "moth", name: "Moth", kind: "Fey", cr8: 1, ac: 13, hp: 2,
                            initiative: 2, speed: "Fly 20 ft.", abilities: Array(repeating: 10, count: 6),
                            details: [], traits: [], actions: [Entry(name: "Bell", text: text)], spells: [], page: page)
            XCTAssertThrowsError(try MonsterMarkdown.validate(m))
            XCTAssertThrowsError(try MonsterMarkdown.encode(m))
        }
    }
}
