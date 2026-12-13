import Foundation
import XCTest
@testable import PartyUp

final class FullSRDTests: XCTestCase {
    func testPrintedInventoryAndSpellCoverage() throws {
        let library = try Library.load()
        let cards = library.monsters
        XCTAssertEqual(cards.count, 331)
        XCTAssertEqual(library.specialForms.map(\.page).sorted(), [109, 131, 136, 166, 232])
        XCTAssertEqual(Set(cards.map(\.name) + library.specialForms.map(\.name)).count, 336)
        XCTAssertEqual(cards.filter { $0.cr8 == 0 }.count, 30)
        XCTAssertEqual(cards.filter { $0.actions.isEmpty }.map(\.name), ["Giant Fly"])
        XCTAssertEqual(cards.filter { !$0.spells.isEmpty }.count, 65)
        let spells = cards.flatMap(\.spells)
        XCTAssertEqual(spells.count, 379)
        XCTAssertEqual(Set(spells.map(\.name)).count, 117)
        for spell in spells + library.specialForms.flatMap(\.spells) {
            for token in ["Casting Time:", "Range:", "Components:", "Duration:", "SRD 5.2.1 · p"] {
                XCTAssertTrue(spell.text.contains(token), spell.name)
            }
        }
        for m in cards {
            XCTAssertEqual(m.abilities.count, 6)
            XCTAssertTrue(m.details.contains { $0.name == "Saving throws" && $0.text.contains("CHA") })
            XCTAssertTrue(m.details.contains { $0.name == "Senses" })
            XCTAssertTrue(m.details.contains { $0.name == "Languages" })
            XCTAssertTrue(m.details.contains { $0.name == "Challenge" })
        }
        let count = cards.reduce(0) { $0 + $1.actions.count + $1.traits.count }
        let extra = library.specialForms.reduce(0) { $0 + $1.actions.count + $1.traits.count }
        XCTAssertEqual(count + extra, 1366)
        XCTAssertEqual(cards.first { $0.id == "gray-ooze" }?.initiative, -2)
        XCTAssertEqual(cards.first { $0.id == "invisible-stalker" }?.initiative, 7)
        let dragon = try XCTUnwrap(cards.first { $0.id == "young-white-dragon" })
        XCTAssertTrue(dragon.details.first { $0.name == "Saving throws" }?.text.contains("INT 2,") == true)
        let iron = try XCTUnwrap(cards.first { $0.id == "iron-golem" })
        XCTAssertTrue(iron.actions.contains { $0.name.contains("Poison Breath") })
        XCTAssertFalse(iron.actions.contains { $0.text.localizedCaseInsensitiveContains("knight") })
    }

    func testEveryFormLevelAndChoiceIsPlayableAndPortable() throws {
        let library = try Library.load()
        let table = Table.inkPreview()
        for form in library.specialForms {
            let base = form.baseLevel ?? 0
            let levels = form.baseLevel == nil ? [0] : Array(base...9)
            let options = form.choices.isEmpty ? [""] : form.choices
            for level in levels {
                for option in options {
                    let card = try XCTUnwrap(form.resolve(level: level, choice: option, summonerHP: 85))
                    XCTAssertEqual(card.cr8, CR.unrated)
                    XCTAssertEqual(CR.label(card.cr8), "—")
                    XCTAssertEqual(card.sharesInitiative, form.initiative == nil)
                    XCTAssertNil(EncounterBuilder.roll(bestiary: [card], count: 1, totalCR8: 0))
                    switch form.id {
                    case "animated-object":
                        XCTAssertEqual(card.hp, ["Huge": 40, "Large": 20][option] ?? 10)
                        XCTAssertEqual(card.ac, 15)
                    case "otherworldly-steed":
                        XCTAssertEqual(card.hp, 5 + 10 * level)
                        XCTAssertEqual(card.ac, 10 + level)
                        XCTAssertEqual(card.speed.contains("Fly"), level >= 4)
                    case "giant-insect":
                        XCTAssertEqual(card.hp, 30 + 10 * (level - 4))
                        XCTAssertEqual(card.ac, 11 + level)
                        XCTAssertEqual(card.speed.contains("Fly"), option == "Wasp")
                    case "draconic-spirit":
                        XCTAssertEqual(card.hp, 50 + 10 * (level - 5))
                        XCTAssertEqual(card.ac, 14 + level)
                    case "avatar-of-death":
                        XCTAssertEqual(card.initiative, 3)
                        XCTAssertEqual(card.hp, 42)
                        XCTAssertNil(form.resolve(level: level, choice: option, summonerHP: nil))
                    default: XCTFail(form.id)
                    }
                    let variant = try library.variantDraft(from: card).makeMonster()
                    let bytes = try BestiaryStore.document(for: variant)
                    let clone = try MonsterMarkdown.parse(String(decoding: bytes, as: UTF8.self))
                    XCTAssertEqual(clone, variant)
                    XCTAssertEqual(clone.spells, card.spells)
                    XCTAssertEqual(clone.actions, card.actions)
                    XCTAssertEqual(clone.sharesInitiative, card.sharesInitiative)
                    XCTAssertEqual(clone.cr8, CR.unrated)
                    XCTAssertTrue(clone.credits?.first?.text.contains("CC BY 4.0") == true)
                    table.begin(.custom, library: library)
                    table.draft.adjust(clone, by: 1)
                    table.prepare()
                    if clone.sharesInitiative { XCTAssertNil(table.draft.rolls[clone.id]) }
                    table.start(totals: [12, 10, 8])
                    let actor = try XCTUnwrap(table.combat?.order.first { $0.monster == clone })
                    if clone.sharesInitiative { XCTAssertEqual(actor.initiative, 12) }
                    XCTAssertEqual(actor.hp, card.hp)
                    table.end()
                }
            }
        }
    }

    func testCompleteCRRangeAvailableForEveryEncounterSlot() throws {
        let library = try Library.load()
        let draft = Draft()
        draft.mode = .random
        for (n, total) in [(1,"0"), (1,"1/8"), (1,"1/2"), (1,"30"), (20,"600"), (20,"599/2")] {
            draft.count = n
            draft.target = total
            draft.roll(library.monsters)
            XCTAssertTrue(draft.ready, total)
            XCTAssertEqual(draft.picked.count, n)
            XCTAssertEqual(draft.total, CR.parseTotal(total))
        }
    }
}
