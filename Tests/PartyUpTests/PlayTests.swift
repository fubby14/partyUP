import Foundation
import XCTest
@testable import PartyUp

final class PlayTests: XCTestCase {
    private func isolatedStore() -> PartyStore {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PartyUpTests-\(UUID())", isDirectory: true)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
        }
        return PartyStore(url: folder.appendingPathComponent("party.json"))
    }

    func testRosterSurvivesReopeningAndEdits() throws {
        let store = isolatedStore()
        let table = Table(store: store)
        XCTAssertNil(table.readError)
        XCTAssertTrue(table.party.isEmpty)
        try table.saveParty(["  A  ", "", " B", " \n "])
        let reopened = Table(store: store)
        XCTAssertEqual(reopened.party, ["A", "B"])
        try reopened.saveParty(["B", "C"])
        XCTAssertEqual(Table(store: store).party, ["B", "C"])
        try reopened.saveParty([])
        XCTAssertTrue(Table(store: store).party.isEmpty)
    }

    func testCorruptRosterCannotBeOverwritten() throws {
        let store = isolatedStore()
        try store.save(["A"])
        let damaged = Data("[\"A\",".utf8)
        try damaged.write(to: store.url)
        let table = Table(store: store)
        XCTAssertNotNil(table.readError)
        XCTAssertThrowsError(try table.saveParty(["B"]))
        XCTAssertEqual(try Data(contentsOf: store.url), damaged)
    }

    func testCustomEncounterInspectionHPAndRound() throws {
        let library = try Library.load()
        let gargoyle = try XCTUnwrap(library.monsters.first { $0.id == "gargoyle" })
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        XCTAssertEqual(gargoyle.initiative, 2)
        XCTAssertNotEqual(gargoyle.initiative, (gargoyle.abilities[1] - 10) / 2)
        let table = Table(store: isolatedStore())
        try table.saveParty(["A", "B"])
        table.begin(.custom, library: library)
        table.prepare()
        XCTAssertEqual(table.screen, .custom)
        let draft = table.draft
        for creature in [gargoyle, priest, priest, gargoyle] { draft.adjust(creature, by: 1) }
        draft.adjust(priest, by: -1)
        XCTAssertEqual(draft.quantity(priest), 1)
        XCTAssertEqual(draft.quantity(gargoyle), 2)
        table.prepare()
        XCTAssertEqual(table.screen, .initiative)
        XCTAssertEqual(draft.rolls.count, 2)
        for creature in draft.groups {
            let roll = try XCTUnwrap(draft.rolls[creature.id])
            XCTAssertTrue((1...20).contains(roll - creature.initiative))
        }
        table.start(totals: [30])
        XCTAssertNil(table.combat)
        table.start(totals: [30, -1])
        XCTAssertEqual(table.screen, .combat)
        let battle = try XCTUnwrap(table.combat)
        XCTAssertEqual(battle.order.count, 5)
        XCTAssertEqual(battle.current.name, "A")
        let pair = battle.order.filter { $0.monster == gargoyle }
        let first = try XCTUnwrap(pair.first)
        let second = try XCTUnwrap(pair.last)
        XCTAssertNotEqual(first.name, second.name)
        XCTAssertEqual(first.initiative, second.initiative)
        XCTAssertEqual(first.initiative, draft.rolls[gargoyle.id])
        table.inspectedID = second.id
        table.inspectedID = try XCTUnwrap(battle.order.first { $0.monster == priest }).id
        XCTAssertEqual(table.combat?.current.id, battle.current.id)
        func hp(_ member: Combatant) -> Int? {
            table.combat?.order.first { $0.id == member.id }?.hp
        }
        table.combat?.changeHP(id: first.id, delta: -9)
        XCTAssertEqual(hp(first), gargoyle.hp - 9)
        XCTAssertEqual(hp(second), gargoyle.hp)
        table.combat?.changeHP(id: first.id, delta: 3)
        XCTAssertEqual(hp(first), gargoyle.hp - 6)
        table.combat?.undoHP()
        XCTAssertEqual(hp(first), gargoyle.hp - 9)
        table.combat?.undoHP()
        XCTAssertEqual(hp(first), gargoyle.hp)
        for member in battle.order {
            XCTAssertEqual(table.combat?.current.id, member.id)
            if member.monster != nil { XCTAssertEqual(table.inspectedID, member.id) }
            table.advance()
        }
        XCTAssertEqual(table.combat?.round, 2)
        XCTAssertEqual(table.combat?.current.id, battle.current.id)
        table.end()
        XCTAssertEqual(table.screen, .home)
        XCTAssertNil(table.inspectedID)
        XCTAssertNil(table.combat)
        XCTAssertTrue(table.draft.picked.isEmpty)
        XCTAssertEqual(Table(store: table.store).party, ["A", "B"])
    }

    func testRandomEncounterPinnedRerollAndStart() throws {
        let library = try Library.load()
        let table = Table(store: isolatedStore())
        try table.saveParty(["A"])
        table.begin(.random, library: library)
        let draft = table.draft
        XCTAssertEqual(table.screen, .random)
        XCTAssertTrue(draft.ready)
        XCTAssertEqual(draft.picked.count, 2)
        XCTAssertEqual(draft.total, 24)
        let preview = draft.picked
        let pin = try XCTUnwrap(preview.last)
        draft.pins = [1]
        draft.roll(library.monsters)
        XCTAssertEqual(draft.kept, [pin])
        XCTAssertNotEqual(draft.picked.map(\.id).sorted(), preview.map(\.id).sorted())
        XCTAssertEqual(draft.total, 24)
        table.prepare()
        XCTAssertEqual(table.screen, .initiative)
        table.start(totals: [10])
        XCTAssertEqual(table.screen, .combat)
        let battle = try XCTUnwrap(table.combat)
        XCTAssertEqual(battle.order.compactMap { $0.monster?.id }.sorted(), draft.picked.map(\.id).sorted())
        XCTAssertEqual(battle.order.first { $0.monster == nil }?.initiative, 10)
        table.end()
        XCTAssertEqual(table.screen, .home)
    }

    func testInvalidTargetsPreservePreviewAndFractionalSuggestionsWork() throws {
        let library = try Library.load()
        let pool = library.monsters
        let table = Table(store: isolatedStore())
        try table.saveParty(["A"])
        table.begin(.random, library: library)
        let draft = table.draft
        let original = draft.picked
        for invalid in ["", "-1", "1/0", "1/3", "NaN", "0.1", "200"] {
            draft.target = invalid
            draft.roll(pool)
            XCTAssertNotNil(draft.message, invalid)
            XCTAssertFalse(draft.ready, invalid)
            XCTAssertEqual(draft.picked, original, invalid)
            table.prepare()
            XCTAssertEqual(table.screen, .random, invalid)
            XCTAssertTrue(draft.rolls.isEmpty)
        }
        let suggestions = EncounterBuilder.targets(bestiary: pool, count: 2)
        XCTAssertTrue(suggestions.contains(6))
        XCTAssertEqual(CR.parse("3/4"), 6)
        XCTAssertEqual(CR.parse("0,75"), 6)
        XCTAssertEqual(CR.label(6), "¾")
        for target in suggestions {
            draft.target = CR.input(target)
            draft.roll(pool)
            XCTAssertTrue(draft.ready)
            XCTAssertEqual(draft.total, target)
        }
        draft.pins = [0, 1]
        draft.count = 1
        draft.roll(pool)
        XCTAssertNotNil(draft.message)
        XCTAssertFalse(draft.ready)
    }

    func testBundledAttributionAndSpellCards() throws {
        let library = try Library.load()
        let attribution = try XCTUnwrap(library.notice.components(separatedBy: "\n\n").first)
        XCTAssertTrue(attribution.contains("System Reference Document 5.2.1"))
        XCTAssertTrue(attribution.contains("Wizards of the Coast LLC"))
        XCTAssertTrue(attribution.contains("https://www.dndbeyond.com/srd"))
        XCTAssertTrue(attribution.contains("https://creativecommons.org/licenses/by/4.0/legalcode"))
        XCTAssertTrue(library.notice.contains("CC BY 4.0"))
        XCTAssertTrue(library.notice.contains("MIT"))
        XCTAssertTrue(library.notice.contains("Changes"))
        for creature in library.monsters {
            XCTAssertGreaterThan(creature.page, 0)
            // Some CR 0 animals have no listed actions in the SRD.
            if creature.cr8 > 0 { XCTAssertFalse(creature.actions.isEmpty, creature.name) }
            XCTAssertTrue(creature.actions.allSatisfy { !$0.text.isEmpty }, creature.name)
            XCTAssertTrue(creature.spells.allSatisfy { !$0.text.isEmpty })
        }
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        let guardians = try XCTUnwrap(priest.spells.first { $0.name == "Spirit Guardians" })
        XCTAssertTrue(guardians.text.contains("3d8"))
        // The full spell is reusable. Its caster-specific save DC is in the stat block.
        XCTAssertTrue(priest.actions.contains { $0.name == "Spellcasting" && $0.text.contains("DC 13") })
        XCTAssertTrue(guardians.text.localizedCaseInsensitiveContains("concentration"))
        let acolyte = try XCTUnwrap(library.monsters.first { $0.id == "priest-acolyte" })
        XCTAssertTrue(acolyte.spells.contains { $0.name == "Healing Word" && $0.text.contains("2d4") })
    }
}
