import Foundation
import Observation

enum Screen { case home, custom, random, initiative, combat }

// Rolls belong to one encounter. Only the member is saved with the roster.
struct PartyRoll {
    let member: PartyMember
    var text = ""
    var die: Int?

    var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var total: Int? {
        Int(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "−", with: "-"))
    }
}

@Observable final class Table {
    let store: PartyStore
    private(set) var partyRolls = [PartyRoll]()
    var party: [String] { partyRolls.map { $0.member.name } }
    var partyTotals: [Int]? {
        let totals = partyRolls.compactMap(\.total)
        return !totals.isEmpty && totals.count == partyRolls.count ? totals : nil
    }
    var screen = Screen.home
    var draft = Draft()
    // Only unfinished encounters are parked, for the life of this window.
    private var paused = [Screen: (draft: Draft, rolls: [PartyRoll])]()
    var combat: Combat?
    var inspectedID: UUID?
    var readError: String?

    init(store: PartyStore = .local) {
        self.store = store
        do { partyRolls = try store.loadMembers().map { PartyRoll(member: $0) } }
        catch { readError = "Couldn’t open the party file. Your saved roster has been left untouched.\n\(error.localizedDescription)" }
    }

    func saveParty(_ names: [String]) throws {
        try saveMembers(names.map { PartyMember(name: $0) })
    }

    func saveMembers(_ members: [PartyMember]) throws {
        guard readError == nil else { throw CocoaError(.fileReadCorruptFile) }
        let clean = members.compactMap { member -> PartyMember? in
            let name = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : PartyMember(name: name, bonus: member.bonus)
        }
        try store.saveMembers(clean)
        partyRolls = clean.map { PartyRoll(member: $0) }
    }

    func enterPartyTotal(_ text: String, at index: Int) {
        partyRolls[index].text = text
        partyRolls[index].die = nil
    }

    // A typed value, including zero or an unfinished edit, is never replaced.
    func rollParty(reroll: Bool = false, d20: () -> Int = { Int.random(in: 1...20) }) {
        for i in partyRolls.indices {
            let row = partyRolls[i]
            guard reroll ? row.die != nil : row.isBlank else { continue }
            let die = d20()
            partyRolls[i].die = die
            partyRolls[i].text = String(die + row.member.bonus)
        }
    }

    func begin(_ mode: Screen, library: Library) {
        if let saved = paused.removeValue(forKey: mode) {
            draft = saved.draft
            if saved.rolls.map(\.member) == partyRolls.map(\.member) {
                partyRolls = saved.rolls
            } else {
                draft.resetInitiativeChoices()
            }
            draft.refresh(from: library)
            screen = mode
            return
        }
        startOver(mode, library: library)
    }

    func pausedDraft(_ mode: Screen) -> Draft? { paused[mode]?.draft }

    func startOver(_ mode: Screen, library: Library) {
        paused[mode] = nil
        partyRolls = partyRolls.map { PartyRoll(member: $0.member) }
        draft = Draft()
        draft.mode = mode
        if mode == .random { draft.roll(library.monsters) }
        screen = mode
    }

    func prepare() {
        guard draft.ready, !party.isEmpty else { return }
        draft.rollInitiative()
        screen = .initiative
    }

    var initiativeSlots: [InitiativeSlot] {
        InitiativeSlot.lineup(party: party, monsters: draft.picked)
    }

    var summonerOptions: [InitiativeSlot] {
        initiativeSlots.filter { !$0.sharesInitiative }
    }

    func summoner(for group: Monster, copy: Int = 0) -> InitiativeSlot? {
        let choices = summonerOptions
        if let choice = draft.summonerID(group.id, copy: copy), let match = choices.first(where: { $0.id == choice }) {
            return match
        }
        return choices.first
    }

    func sharedTotal(for group: Monster, copy: Int = 0) -> Int? {
        summoner(for: group, copy: copy)?.total(party: partyRolls.map(\.total), rolls: draft.rolls)
    }

    func preview(totals: [Int]) -> [InitiativeTurn] {
        InitiativeTurn.ordered(party: party, totals: totals, monsters: draft.picked,
                               rolls: draft.rolls, tieOrder: draft.tieOrder, summoner: draft.summonerID)
    }

    func moveTied(_ id: InitiativeSlot.ID, at total: Int, by offset: Int) {
        guard let totals = partyTotals, offset == -1 || offset == 1 else { return }
        var tied = preview(totals: totals).filter { $0.initiative == total }.map(\.id)
        guard let index = tied.firstIndex(of: id), tied.indices.contains(index + offset) else { return }
        tied.swapAt(index, index + offset)
        draft.tieOrder[total] = Dictionary(uniqueKeysWithValues: tied.enumerated().map { ($1, $0) })
    }

    func battle(totals: [Int]) -> Combat {
        Combat(turns: preview(totals: totals))
    }

    func start(totals: [Int]) {
        guard totals.count == party.count, !party.isEmpty, !draft.picked.isEmpty else { return }
        let battle = self.battle(totals: totals)
        combat = battle
        inspectedID = battle.order.first(where: { $0.monster != nil })?.id
        screen = .combat
    }

    func advance() {
        combat?.nextTurn()
        inspectCurrentMonster()
    }

    func previousTurn() {
        guard combat?.canGoBack == true else { return }
        combat?.previousTurn()
        inspectCurrentMonster()
    }

    private func inspectCurrentMonster() {
        if let turn = combat?.current, turn.monster != nil { inspectedID = turn.id }
    }

    func end() {
        if screen == .random || (screen == .custom && !draft.picked.isEmpty) {
            paused[screen] = (draft, partyRolls)
        }
        screen = .home
        partyRolls = partyRolls.map { PartyRoll(member: $0.member) }
        combat = nil
        inspectedID = nil
        draft = Draft()
    }
}

@Observable final class Draft {
    var mode = Screen.custom
    var catalogSearch = ""
    var catalogRating = CRFilter.lowFirst
    var picked: [Monster] = []
    var count = 2
    var target = "3"
    var pins = Set<Int>()
    var message: String?
    var rolls: [String: Int] = [:]
    var summoners: [String: InitiativeSlot.ID] = [:]
    var copySummoners: [String: [Int: InitiativeSlot.ID]] = [:]
    var tieOrder: [Int: [InitiativeSlot.ID: Int]] = [:]

    func summonerID(_ group: String, copy: Int) -> InitiativeSlot.ID? {
        copySummoners[group]?[copy] ?? summoners[group]
    }

    func assignSummoner(_ id: InitiativeSlot.ID, to group: String, copy: Int? = nil) {
        if let copy {
            copySummoners[group, default: [:]][copy] = id
        } else {
            summoners[group] = id
            copySummoners[group] = nil
        }
    }

    func resetInitiativeChoices() {
        summoners = [:]
        copySummoners = [:]
        tieOrder = [:]
    }

    var groups: [Monster] {
        var seen = Set<String>()
        return picked.filter { seen.insert($0.id).inserted }
    }
    var total: Int { picked.reduce(0) { $0 + max(0, $1.cr8) } }
    var unratedCount: Int { picked.filter { $0.cr8 < 0 }.count }
    var kept: [Monster] { picked.indices.filter { pins.contains($0) }.map { picked[$0] } }
    func quantity(_ monster: Monster) -> Int { picked.filter { $0.id == monster.id }.count }

    // Follow edits by ID, leaving configured forms and the order of pins intact.
    // A renamed personal card can also uncover a previously shadowed SRD name.
    func refresh(from library: Library) {
        if case .only(let cr) = catalogRating, cr != CR.unrated, !library.challengeRatings.contains(cr) {
            catalogRating = .lowFirst
        }
        let previous = picked
        picked = previous.map { old in
            library.monsters.first { $0.isPersonal == old.isPersonal && $0.sourceID == old.sourceID } ?? old
        }
        guard previous != picked, mode == .random else { return }
        if kept.contains(where: { $0.cr8 == CR.unrated }) {
            message = "A kept creature no longer has a CR. Unpin it to roll again."
        } else {
            message = ready ? nil : "A creature changed. Check the total or roll again."
        }
    }

    func adjust(_ monster: Monster, by delta: Int) {
        if delta > 0 {
            picked.append(monster)
        } else if let index = picked.lastIndex(where: { $0.id == monster.id }) {
            picked.remove(at: index)
        }
    }

    var ready: Bool {
        !picked.isEmpty && (mode == .custom || (unratedCount == 0 && count == picked.count && CR.parseTotal(target) == total))
    }

    func roll(_ bestiary: [Monster]) {
        let locked = kept
        guard let target8 = CR.parseTotal(target) else {
            message = "Enter a total CR such as 3, 1.5, or 1/2."
            return
        }
        guard locked.count <= count else {
            message = "Unpin a creature or raise the count to at least \(locked.count)."
            return
        }
        guard let next = EncounterBuilder.roll(bestiary: bestiary, count: count, totalCR8: target8,
                                               kept: locked, previous: picked) else {
            message = locked.isEmpty ? "No exact match in this bestiary. Try a nearby total." :
                "No exact match with those pins. Unpin a creature or try another total."
            return
        }
        message = next.map(\.id).sorted() == picked.map(\.id).sorted() ?
            "Only one combination fits. Change the count, total, or pins for more options." : nil
        picked = next
        pins = Set(locked.indices)
    }

    func rollInitiative(d20: () -> Int = { Int.random(in: 1...20) }) {
        let independent = groups.filter { !$0.sharesInitiative }
        rolls = Dictionary(uniqueKeysWithValues: independent.map { ($0.id, d20() + $0.initiative) })
    }
}

// The separately identified preview app and offscreen proofs never read or save
// the regular party. Editing a preview roster writes to a fresh temporary profile.
extension Table {
    static func inkPreview() -> Table {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PartyUp-Preview-" + UUID().uuidString)
        let sample = Table(store: PartyStore(url: folder.appendingPathComponent("party.json")))
        sample.partyRolls = [
            PartyRoll(member: PartyMember(name: "Aster", bonus: 3)),
            PartyRoll(member: PartyMember(name: "Bramble", bonus: -1)),
            PartyRoll(member: PartyMember(name: "Clover"))
        ]
        return sample
    }
}
