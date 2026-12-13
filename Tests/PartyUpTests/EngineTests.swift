import XCTest
@testable import PartyUp

final class EngineTests: XCTestCase {
    private func creature(_ name: String, _ cr8: Int) -> Monster {
        Monster(id: name, name: name, kind: "Test", cr8: cr8, ac: 10, hp: 11,
                initiative: 1, speed: "", abilities: Array(repeating: 10, count: 6),
                details: [], traits: [], actions: [], spells: [], page: 0)
    }

    func testFractionalTargetsAndInvalidRequests() {
        let a = creature("A", 2), b = creature("B", 8)
        let pool = [a, b]
        XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 2), [4, 10, 16])
        XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 2, kept: [a]), [4, 10])
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 9))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 16, kept: [a]))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 1, totalCR8: 4, kept: [a, a]))
        XCTAssertNil(EncounterBuilder.roll(bestiary: [], count: 2, totalCR8: 0))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 0, totalCR8: 0))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: .max, totalCR8: .max))
        XCTAssertEqual(EncounterBuilder.roll(bestiary: [b], count: 20, totalCR8: 160)?.count, 20)
    }

    func testRerollsFindDifferentCompositionAndKeepCopies() throws {
        let a = creature("A", 8), b = creature("B", 16), c = creature("C", 24)
        let pool = [a, b, c]
        let next = try XCTUnwrap(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 32,
                                                      previous: [c, a]))
        XCTAssertEqual(next, [b, b])
        let pinned = try XCTUnwrap(EncounterBuilder.roll(bestiary: pool, count: 4, totalCR8: 48,
                                                        kept: [a, a], previous: [a, b, a, b]))
        XCTAssertEqual(Array(pinned.prefix(2)), [a, a])
        XCTAssertEqual(pinned.map(\.id).sorted(), ["A", "A", "A", "C"])
        XCTAssertEqual(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 32,
                                             kept: [c], previous: [c, a]), [c, a])
    }

    func testInitiativeTiesAndRounds() {
        let a = creature("A", 8), b = creature("B", 16)
        var combat = Combat(party: ["P", "P", "P 1"], totals: [2, 15, -2],
                            monsters: [a, b, a], rolls: ["A": 15, "B": 15])
        XCTAssertEqual(combat.order.map(\.initiative), [15, 15, 15, 15, 2, -2])
        XCTAssertEqual(combat.order.compactMap { $0.monster?.id }, ["A", "A", "B"])
        XCTAssertEqual(Set(combat.order.map(\.name)).count, 6)
        XCTAssertEqual(Set(combat.order.map(\.id)).count, 6)
        for member in combat.order {
            XCTAssertEqual(combat.current.id, member.id)
            XCTAssertEqual(combat.round, 1)
            combat.nextTurn()
        }
        XCTAssertEqual(combat.round, 2)
        XCTAssertEqual(combat.current, combat.order.first)
    }

    func testSeparateHPClampAndUndoAcrossTurns() {
        let a = creature("A", 8)
        var combat = Combat(party: ["P"], totals: [20], monsters: [a, a], rolls: ["A": 6])
        let ids = combat.order.map(\.id)
        combat.changeHP(id: ids[0], delta: -2)
        combat.changeHP(id: ids[1], delta: .max)
        XCTAssertFalse(combat.canUndo)
        combat.changeHP(id: ids[1], delta: -5)
        combat.changeHP(id: ids[2], delta: .min)
        XCTAssertEqual(combat.order.map(\.hp), [0, 6, 0])
        XCTAssertEqual(combat.current.id, ids[0])
        combat.nextTurn()
        combat.changeHP(id: ids[2], delta: 4)
        XCTAssertEqual(combat.order.map(\.hp), [0, 6, 4])
        combat.undoHP()
        XCTAssertEqual(combat.order.map(\.hp), [0, 6, 0])
        combat.undoHP()
        XCTAssertEqual(combat.order.map(\.hp), [0, 6, 11])
        combat.undoHP()
        XCTAssertEqual(combat.order.map(\.hp), [0, 11, 11])
        XCTAssertEqual(combat.current.id, ids[1])
        XCTAssertFalse(combat.canUndo)
    }
}
