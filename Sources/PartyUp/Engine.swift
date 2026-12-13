import Foundation

enum EncounterBuilder {
    // Bit n at a total means the pins plus exactly n more creatures can
    // reach that total. One UInt32 covers every supported count (0...20).
    // Work scales with distinct CRs and the budget, never the combinations.
    private struct Possibilities {
        let counts: [UInt32]

        init?(_ bestiary: [Monster], count: Int, kept: [Monster], limit: Int) {
            guard (1...20).contains(count), kept.count <= count, (0...CR.maximumBudget).contains(limit),
                  kept.allSatisfy({ (0...limit).contains($0.cr8) && bestiary.contains($0) }) else { return nil }
            let initial = kept.reduce(0) { $0 + $1.cr8 }
            guard initial <= limit else { return nil }
            // Negative values denote forms without a CR, distinct from CR 0.
            var costs = Set(bestiary.lazy.map(\.cr8).filter { (0...(limit - initial)).contains($0) })
            let hasZero = costs.remove(0) != nil
            let ceiling = min(limit, initial + (count - kept.count) * (costs.max() ?? 0))
            var reachable = [UInt32](repeating: 0, count: ceiling + 1)
            // Zero-cost creatures can fill any number of unused slots.
            reachable[initial] = hasZero ? .max : 1
            let positive = costs.sorted()
            for total in (initial + 1)..<reachable.count {
                var previous: UInt32 = 0
                for cost in positive {
                    if cost > total - initial { break }
                    previous |= reachable[total - cost]
                }
                reachable[total] = previous << 1
            }
            counts = reachable
        }

        func allows(_ total: Int, slots: Int) -> Bool {
            counts.indices.contains(total) && counts[total] & (UInt32(1) << slots) != 0
        }
    }

    static func targets(bestiary: [Monster], count: Int, kept: [Monster] = []) -> [Int] {
        guard let sums = Possibilities(bestiary, count: count, kept: kept, limit: CR.maximumBudget) else { return [] }
        return sums.counts.indices.filter { sums.allows($0, slots: count - kept.count) }
    }

    static func roll(bestiary: [Monster], count: Int, totalCR8: Int,
                     kept: [Monster] = [], previous: [Monster] = []) -> [Monster]? {
        guard let sums = Possibilities(bestiary, count: count, kept: kept, limit: totalCR8),
              sums.allows(totalCR8, slots: count - kept.count) else { return nil }
        var budget = totalCR8
        var slots = count - kept.count
        if slots == 0 { return kept }
        let pool = bestiary.indices.filter { (0...totalCR8).contains(bestiary[$0].cr8) }
        var drawn: [Monster] = []

        // Any different lineup of the same size has more copies of at least
        // one species. Reserve those copies if possible, avoiding retry loops.
        if previous.count == count {
            var old = Dictionary(grouping: previous, by: \.id).mapValues(\.count)
            for monster in kept { old[monster.id, default: 0] -= 1 }
            var options: [(Int, Int)] = []
            for index in pool {
                let monster = bestiary[index]
                let copies = max(1, old[monster.id, default: 0] + 1)
                if copies <= slots, sums.allows(budget - copies * monster.cr8, slots: slots - copies) {
                    options.append((index, copies))
                }
            }
            if let (index, copies) = options.randomElement() {
                let monster = bestiary[index]
                drawn.append(contentsOf: repeatElement(monster, count: copies))
                slots -= copies
                budget -= copies * monster.cr8
            }
        }

        while slots > 0 {
            let options = pool.filter { sums.allows(budget - bestiary[$0].cr8, slots: slots - 1) }
            guard let index = options.randomElement() else { return nil }
            let monster = bestiary[index]
            drawn.append(monster)
            budget -= monster.cr8
            slots -= 1
        }
        return kept + drawn.shuffled()
    }
}

struct Combatant: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let monster: Monster?
    let initiative: Int
    var hp: Int
}

// A summoner is a particular party row or an individual creature, never
// just a name. The chooser, preview and combat all use the same labels.
struct InitiativeSlot: Identifiable {
    enum ID: Hashable {
        case party(Int)
        case creature(String, Int)
    }
    let id: ID
    let name: String
    let monster: Monster?
    var sharesInitiative: Bool { monster?.sharesInitiative == true }

    func total(party: [Int?], rolls: [String: Int]) -> Int? {
        switch id {
        case .party(let i): return party.indices.contains(i) ? party[i] : nil
        case .creature(let id, _): return rolls[id]
        }
    }

    static func lineup(party: [String], monsters: [Monster]) -> [InitiativeSlot] {
        let names = party + monsters.map(\.displayName)
        let counts = Dictionary(grouping: names, by: { $0 }).mapValues(\.count)
        var suffixes: [String: Int] = [:]
        func label(_ name: String) -> String {
            guard counts[name, default: 0] > 1 else { return name }
            // Leave existing names like "Wolf 1" intact.
            var candidate: String
            repeat {
                suffixes[name, default: 0] += 1
                candidate = "\(name) \(suffixes[name, default: 0])"
            } while counts[candidate] != nil
            return candidate
        }

        var slots = party.enumerated().map { i, name in
            InitiativeSlot(id: .party(i), name: label(name), monster: nil)
        }
        let copies = Dictionary(grouping: monsters, by: \.id)
        var seen = Set<String>()
        for monster in monsters where seen.insert(monster.id).inserted {
            for (index, member) in copies[monster.id, default: []].enumerated() {
                slots.append(InitiativeSlot(id: .creature(member.id, index),
                                            name: label(member.displayName), monster: member))
            }
        }
        return slots
    }
}

// A leader and its summons move together. Use stable slot IDs in the preview,
// then allocate independent HP and combat IDs only when the fight starts.
struct InitiativeTurn: Identifiable {
    let leader: InitiativeSlot
    let initiative: Int
    let followers: [InitiativeSlot]
    var id: InitiativeSlot.ID { leader.id }

    static func ordered(party: [String], totals: [Int], monsters: [Monster], rolls: [String: Int],
                        tieOrder: [Int: [InitiativeSlot.ID: Int]] = [:],
                        summoner: (String, Int) -> InitiativeSlot.ID?) -> [InitiativeTurn] {
        let slots = InitiativeSlot.lineup(party: party, monsters: monsters)
        let leaders = slots.filter { !$0.sharesInitiative }
        var followers: [InitiativeSlot.ID: [InitiativeSlot]] = [:]
        if let first = leaders.first {
            let valid = Set(leaders.map(\.id))
            for slot in slots where slot.sharesInitiative {
                guard case .creature(let group, let index) = slot.id else { continue }
                let chosen = summoner(group, index) ?? first.id
                followers[valid.contains(chosen) ? chosen : first.id, default: []].append(slot)
            }
        }
        let partyTotals = totals.map { Optional($0) }
        let turns = (leaders.isEmpty ? slots : leaders).map { leader in
            InitiativeTurn(leader: leader, initiative: leader.total(party: partyTotals, rolls: rolls) ?? 0,
                           followers: followers[leader.id, default: []])
        }
        // Stable sort keeps roster order, then creature order for undecided ties.
        // Newly tied participants follow any choices already made at this total.
        return turns.sorted { lhs, rhs in
            guard lhs.initiative == rhs.initiative else { return lhs.initiative > rhs.initiative }
            guard let chosen = tieOrder[lhs.initiative] else { return false }
            return chosen[lhs.id, default: chosen.count] < chosen[rhs.id, default: chosen.count]
        }
    }
}

struct Combat {
    private(set) var order: [Combatant]
    private(set) var round = 1
    private var turn = 0
    private var changes: [(index: Int, hp: Int, dragID: UUID?)] = []

    var current: Combatant { order[turn] }
    var canUndo: Bool { !changes.isEmpty }

    init(party: [String], totals: [Int], monsters: [Monster], rolls: [String: Int],
         summoners: [String: InitiativeSlot.ID] = [:]) {
        self.init(turns: InitiativeTurn.ordered(party: party, totals: totals, monsters: monsters,
                                               rolls: rolls) { group, _ in summoners[group] })
    }

    init(turns: [InitiativeTurn]) {
        precondition(!turns.isEmpty, "Combat needs a participant.")
        order = turns.flatMap { turn in
            ([turn.leader] + turn.followers).map { slot in
                Combatant(name: slot.name, monster: slot.monster, initiative: turn.initiative,
                          hp: slot.monster?.hp ?? 0)
            }
        }
    }

    mutating func nextTurn() {
        turn = (turn + 1) % order.count
        if turn == 0 { round += 1 }
    }

    var canGoBack: Bool { turn > 0 || round > 1 }

    mutating func previousTurn() {
        guard canGoBack else { return }
        if turn == 0 {
            round -= 1
            turn = order.count - 1
        } else {
            turn -= 1
        }
    }

    mutating func changeHP(id: UUID, delta: Int) {
        guard let index = order.firstIndex(where: { $0.id == id }),
              let monster = order[index].monster else { return }
        let old = order[index].hp
        // Clamp before adding so even very large amounts cannot overflow.
        let amount = min(max(delta, -old), monster.hp - old)
        applyHP(index: index, value: old + amount, dragID: nil)
    }

    mutating func setHP(id: UUID, to value: Int, dragID: UUID? = nil) {
        guard let index = order.firstIndex(where: { $0.id == id }),
              let monster = order[index].monster else { return }
        applyHP(index: index, value: min(max(0, value), monster.hp), dragID: dragID)
    }

    // Live updates reach both the row and inspection card. A complete drag
    // has one undo point, or none if the thumb returned to its starting HP.
    private mutating func applyHP(index: Int, value: Int, dragID: UUID?) {
        let old = order[index].hp
        guard value != old else { return }
        if let dragID, let last = changes.last, last.index == index, last.dragID == dragID {
            if value == last.hp { changes.removeLast() }
        } else {
            changes.append((index, old, dragID))
        }
        order[index].hp = value
    }

    mutating func undoHP() {
        guard let change = changes.popLast() else { return }
        order[change.index].hp = change.hp
    }
}
