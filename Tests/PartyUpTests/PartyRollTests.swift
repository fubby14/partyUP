import Foundation
import XCTest
@testable import PartyUp

final class PartyRollTests: XCTestCase {
    private func temporaryStore() throws -> PartyStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PartyRollTests-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return PartyStore(url: directory.appendingPathComponent("party.json"))
    }

    func testLegacyNamesReadWithoutRewritingThenSaveBonusesByRow() throws {
        let store = try temporaryStore()
        let legacy = Data(#"[ "A", "A", "B" ]"#.utf8)
        try legacy.write(to: store.url)
        let table = Table(store: store)
        XCTAssertEqual(table.party, ["A", "A", "B"])
        XCTAssertEqual(table.partyRolls.map { $0.member.bonus }, [0, 0, 0])
        XCTAssertEqual(try Data(contentsOf: store.url), legacy)

        try table.saveMembers([PartyMember(name: " A ", bonus: 4), PartyMember(name: "A", bonus: -2),
                               PartyMember(name: "  "), PartyMember(name: "B")])
        let restored = Table(store: store)
        XCTAssertEqual(try store.load(), ["A", "A", "B"])
        XCTAssertEqual(restored.partyRolls.map { $0.member.bonus }, [4, -2, 0])
        var dice = [3, 20, 1].makeIterator()
        restored.rollParty { dice.next() ?? 10 }
        XCTAssertEqual(restored.partyTotals, [7, 18, 1])
        XCTAssertTrue(Table(store: store).partyRolls.allSatisfy(\.isBlank))
    }

    func testBonusValidationAndOverflowProtection() throws {
        XCTAssertEqual(PartyMember.parseBonus(" "), 0)
        XCTAssertEqual(PartyMember.parseBonus(" +7 "), 7)
        XCTAssertEqual(PartyMember.parseBonus("−2"), -2)
        for value in ["-", "2.5", "d20", "+-2", String(Int.max)] {
            XCTAssertNil(PartyMember.parseBonus(value))
        }
        let store = try temporaryStore()
        let invalid = Data("[{\"name\":\"A\",\"bonus\":\(Int.max)}]".utf8)
        try invalid.write(to: store.url)
        let table = Table(store: store)
        XCTAssertNotNil(table.readError)
        XCTAssertThrowsError(try table.saveMembers([PartyMember(name: "B")]))
        XCTAssertEqual(try Data(contentsOf: store.url), invalid)
    }

    func testManualValuesAndMonsterRollsSurvivePartyRolls() throws {
        let table = Table.inkPreview()
        let library = try Library.load()
        table.begin(.random, library: library)
        table.prepare()
        let monsters = table.draft.rolls
        XCTAssertFalse(monsters.isEmpty)
        table.enterPartyTotal("0", at: 0)
        table.enterPartyTotal("-3", at: 2)
        table.rollParty { 20 }
        XCTAssertEqual(table.partyTotals, [0, 19, -3])
        table.rollParty { XCTFail("No blanks"); return 4 }
        table.rollParty(reroll: true) { 1 }
        XCTAssertEqual(table.partyTotals, [0, 0, -3])
        XCTAssertEqual(table.draft.rolls, monsters)
        table.start(totals: try XCTUnwrap(table.partyTotals))
        let battle = try XCTUnwrap(table.combat)
        let characters = battle.order.filter { $0.monster == nil }
        XCTAssertEqual(characters.map(\.name), table.party)
        XCTAssertEqual(characters.map(\.initiative), [0, 0, -3])
        table.end()
        XCTAssertTrue(table.partyRolls.allSatisfy(\.isBlank))
        XCTAssertEqual(table.partyRolls.map { $0.member.bonus }, [3, -1, 0])
    }

    func testManualOverrideClearAndInvalidInput() {
        let table = Table.inkPreview()
        table.rollParty { 10 }
        table.enterPartyTotal("−4", at: 0)
        table.enterPartyTotal("", at: 1)
        table.rollParty(reroll: true) { 17 }
        XCTAssertNil(table.partyTotals)
        XCTAssertEqual(table.partyRolls.map(\.text), ["−4", "", "17"])
        table.rollParty { 6 }
        XCTAssertEqual(table.partyTotals, [-4, 5, 17])
        table.enterPartyTotal("2.5", at: 1)
        table.rollParty { XCTFail("An invalid entry is not blank"); return 4 }
        XCTAssertNil(table.partyTotals)
        table.enterPartyTotal("+6", at: 1)
        XCTAssertEqual(table.partyTotals, [-4, 6, 17])
        XCTAssertNil(table.partyRolls[1].die)
    }
}
