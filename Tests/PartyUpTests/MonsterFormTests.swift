import XCTest
@testable import PartyUp

final class MonsterFormTests: XCTestCase {
    func testOnlyNameRequiredAndIDTracksNameUntilOverridden() throws {
        var draft = MonsterDraft()
        XCTAssertThrowsError(try draft.makeMonster())
        draft.name = "  Béll   Hound!  "
        let result = try draft.makeMonster()
        XCTAssertEqual(result.id, "local/bell-hound")
        XCTAssertEqual(result.kind, "Creature")
        XCTAssertEqual(result.speed, "30 ft.")
        XCTAssertEqual([result.ac, result.hp, result.initiative, result.cr8, result.page], [12, 10, 0, 4, 0])
        XCTAssertEqual(result.abilities, Array(repeating: 10, count: 6))
        XCTAssertNil(result.tags)
        draft.name = "Lantern Moth"
        XCTAssertEqual(try draft.makeMonster().id, "local/lantern-moth")
        draft.id = "lantern-wood/bell-hound"
        XCTAssertEqual(try draft.makeMonster().id, draft.id)
    }

    func testImportedCardSurvivesEditsWithoutLosingData() throws {
        let original = Monster(
            id: "lantern-wood/moth", name: "Moth", kind: "Tiny Beast", cr8: 5, ac: 11, hp: 3,
            initiative: -2, speed: "Fly 40 ft.", abilities: [2, 15, 5, 9, 10, 14],
            details: [Entry(name: "Senses", text: "Darkvision")],
            traits: [Entry(name: "Bright", text: "A soft glow.\n\n  Two spaces.  ")],
            actions: [Entry(name: "Signal", text: "Twice"), Entry(name: "Signal", text: "Once")],
            spells: [Entry(name: "Dawn", text: "Near range")],
            page: 0, tags: ["forest", "small, winged", "tier\\one"]
        )
        var draft = MonsterDraft(monster: original)
        XCTAssertEqual(try draft.makeMonster(), original)
        let id = draft.actions[1].id
        draft.actions.removeFirst()
        XCTAssertEqual(draft.actions[0].id, id)
        draft.actions[0].text = "\n  Twice\n\n  Once  \n"
        draft.initiative = "+3"
        draft.tags += ", night"
        let edited = try draft.makeMonster()
        XCTAssertEqual(edited.actions.first?.text, "  Twice\n\n  Once  ")
        XCTAssertEqual(edited.initiative, 3)
        XCTAssertEqual(edited.tags, ["forest", "small, winged", "tier\\one", "night"])
    }

    func testPartialInputAndFormatErrors() throws {
        var draft = MonsterDraft()
        draft.name = "Hound"
        draft.initiative = "−1"
        draft.cr = "⅛"
        XCTAssertEqual(try draft.makeMonster().initiative, -1)
        XCTAssertEqual(try draft.makeMonster().cr8, 1)
        draft.cr = "1/3"
        XCTAssertThrowsError(try draft.makeMonster()) { XCTAssertTrue($0.localizedDescription.contains("CR")) }
        draft.cr = "1/4"
        draft.hp = "3.5"
        XCTAssertThrowsError(try draft.makeMonster()) { XCTAssertTrue($0.localizedDescription.contains("HP")) }
        draft.hp = "5"
        draft.abilities[4] = ""
        XCTAssertThrowsError(try draft.makeMonster()) { XCTAssertTrue($0.localizedDescription.contains("WIS")) }
        draft.abilities[4] = "31"
        XCTAssertThrowsError(try draft.makeMonster())
    }
}
