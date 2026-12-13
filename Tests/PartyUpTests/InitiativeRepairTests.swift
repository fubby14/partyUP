import XCTest
@testable import PartyUp

final class InitiativeRepairTests: XCTestCase {
    private func setup(_ totals: [Int]) throws -> (Table, Monster, Monster) {
        let library = try Library.load()
        let wolf = try XCTUnwrap(library.monsters.first { $0.id == "wolf" })
        let form = try XCTUnwrap(library.specialForms.first { $0.id == "draconic-spirit" })
        let spirit = try XCTUnwrap(form.resolve(level: 5, choice: "Cold", summonerHP: nil))
        let table = Table.inkPreview()
        for (index, total) in totals.enumerated() {
            table.enterPartyTotal(String(total), at: index)
        }
        return (table, wolf, spirit)
    }

    func testFourWayTieCanSettlePartyCreatureAndMixedOrderWithoutChangingScores() throws {
        let (table, wolf, _) = try setup([14, 14, 7])
        table.draft.picked = [wolf, wolf]
        table.draft.rolls = [wolf.id: 14]
        let totals = try XCTUnwrap(table.partyTotals)
        XCTAssertEqual(table.preview(totals: totals).map(\.leader.name),
                       ["Aster", "Bramble", "Wolf 1", "Wolf 2", "Clover"])

        table.moveTied(.party(1), at: 14, by: -1)
        table.moveTied(.creature(wolf.id, 1), at: 14, by: -1)
        table.moveTied(.party(0), at: 14, by: 1)
        let expected = ["Bramble", "Wolf 2", "Aster", "Wolf 1", "Clover"]
        XCTAssertEqual(table.preview(totals: totals).map(\.leader.name), expected)

        // Crossing a score boundary or acting on a stale preview does nothing.
        table.moveTied(.party(1), at: 14, by: -1)
        table.moveTied(.creature(wolf.id, 0), at: 14, by: 1)
        table.moveTied(.party(2), at: 14, by: -1)
        table.enterPartyTotal("", at: 0)
        table.moveTied(.party(1), at: 14, by: 1)
        table.enterPartyTotal("14", at: 0)
        XCTAssertEqual(table.partyTotals, totals)
        XCTAssertEqual(table.draft.rolls, [wolf.id: 14])
        table.start(totals: totals)
        XCTAssertEqual(table.combat?.order.map(\.name), expected)
        XCTAssertEqual(table.combat?.order.map(\.initiative), [14, 14, 14, 14, 7])
    }

    func testIdenticalFormsCanFollowDifferentCastersAndRejoinTheGroup() throws {
        let (table, wolf, spirit) = try setup([18, 12, 8])
        table.draft.picked = [spirit, spirit, wolf]
        table.draft.rolls = [wolf.id: 11]
        table.draft.assignSummoner(.party(0), to: spirit.id)
        table.draft.assignSummoner(.party(1), to: spirit.id, copy: 1)
        let totals = try XCTUnwrap(table.partyTotals)
        let preview = table.battle(totals: totals)
        XCTAssertEqual(preview.order.map(\.name),
                       ["Aster", "\(spirit.name) 1", "Bramble", "\(spirit.name) 2", "Wolf", "Clover"])
        XCTAssertEqual(preview.order.map(\.initiative), [18, 18, 12, 12, 11, 8])
        XCTAssertEqual(table.sharedTotal(for: spirit, copy: 0), 18)
        XCTAssertEqual(table.sharedTotal(for: spirit, copy: 1), 12)
        table.start(totals: totals)
        XCTAssertEqual(table.combat?.order.map(\.name), preview.order.map(\.name))
        XCTAssertEqual(table.combat?.order.map(\.initiative), preview.order.map(\.initiative))

        table.draft.assignSummoner(.party(2), to: spirit.id)
        XCTAssertNil(table.draft.copySummoners[spirit.id])
        XCTAssertEqual(table.battle(totals: totals).order.suffix(3).map(\.initiative), [8, 8, 8])
    }

    func testSummonsStayWithTheirOwnTiedLeaderAndNeverRollOrMoveAlone() throws {
        let (table, wolf, spirit) = try setup([14, 9, 9])
        table.draft.picked = [wolf, spirit, wolf, spirit]
        var rolls = 0
        table.draft.rollInitiative { rolls += 1; return 14 - wolf.initiative }
        XCTAssertEqual(rolls, 1)
        table.draft.assignSummoner(.creature(wolf.id, 1), to: spirit.id)
        table.draft.assignSummoner(.party(0), to: spirit.id, copy: 1)
        table.moveTied(.party(2), at: 9, by: -1)
        table.moveTied(.creature(wolf.id, 1), at: 14, by: -1)
        table.moveTied(.creature(wolf.id, 1), at: 14, by: -1)
        table.moveTied(.creature(spirit.id, 0), at: 14, by: 1)
        let totals = try XCTUnwrap(table.partyTotals)
        let expected = ["Wolf 2", "\(spirit.name) 1", "Aster", "\(spirit.name) 2", "Wolf 1", "Clover", "Bramble"]
        XCTAssertEqual(table.battle(totals: totals).order.map(\.name), expected)

        table.draft.rollInitiative { 1 }
        XCTAssertEqual(table.sharedTotal(for: spirit, copy: 0), 1 + wolf.initiative)
        XCTAssertEqual(table.sharedTotal(for: spirit, copy: 1), 14)
        table.draft.rollInitiative { 14 - wolf.initiative }
        XCTAssertEqual(table.battle(totals: totals).order.map(\.name), expected)
        table.draft.resetInitiativeChoices()
        XCTAssertTrue(table.draft.summoners.isEmpty)
        XCTAssertTrue(table.draft.copySummoners.isEmpty)
        XCTAssertTrue(table.draft.tieOrder.isEmpty)
        XCTAssertEqual(table.draft.rolls, [wolf.id: 14])
    }
}
