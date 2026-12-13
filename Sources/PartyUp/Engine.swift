import Foundation

enum EncounterBuilder {
    // Each row contains the attainable totals for the kept monsters plus
    // that many open slots. Eighths avoid rounding fractional CR.
    private static func sums(bestiary: [Monster], count: Int, kept: [Monster]) -> [Set<Int>]? {
        guard (1...20).contains(count), kept.count <= count,
              bestiary.allSatisfy({ (0...1600).contains($0.cr8) }),
              kept.allSatisfy({ bestiary.contains($0) }) else { return nil }

        let initial = kept.reduce(0) { $0 + $1.cr8 }
        guard initial <= 1600 else { return nil }
        let costs = Set(bestiary.map(\.cr8))
        var rows: [Set<Int>] = [[initial]]
        for i in 0..<(count - kept.count) {
            var next = Set<Int>()
            for total in rows[i] {
                for cost in costs where total + cost <= 1600 {
                    next.insert(total + cost)
                }
            }
            rows.append(next)
        }
        return rows
    }

    static func targets(bestiary: [Monster], count: Int, kept: [Monster] = []) -> [Int] {
        sums(bestiary: bestiary, count: count, kept: kept)?.last?.sorted() ?? []
    }

    static func roll(bestiary: [Monster], count: Int, totalCR8: Int,
                     kept: [Monster] = [], previous: [Monster] = []) -> [Monster]? {
        guard let rows = sums(bestiary: bestiary, count: count, kept: kept),
              rows.last?.contains(totalCR8) == true else { return nil }
        var budget = totalCR8
        var slots = count - kept.count
        var drawn: [Monster] = []

        // Any different lineup of the same size has more copies of at least
        // one species. Reserve those copies if possible, avoiding retry loops.
        if previous.count == count {
            var old = Dictionary(grouping: previous, by: \.id).mapValues(\.count)
            for monster in kept { old[monster.id, default: 0] -= 1 }
            var options: [(Monster, Int)] = []
            for monster in bestiary {
                let copies = max(1, old[monster.id, default: 0] + 1)
                if copies <= slots, rows[slots - copies].contains(budget - copies * monster.cr8) {
                    options.append((monster, copies))
                }
            }
            if let (monster, copies) = options.randomElement() {
                drawn.append(contentsOf: repeatElement(monster, count: copies))
                slots -= copies
                budget -= copies * monster.cr8
            }
        }

        while slots > 0 {
            let options = bestiary.filter { rows[slots - 1].contains(budget - $0.cr8) }
            guard let monster = options.randomElement() else { return nil }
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

struct Combat {
    private(set) var order: [Combatant]
    private(set) var round = 1
    private var turn = 0
    private var changes: [(index: Int, hp: Int)] = []

    var current: Combatant { order[turn] }
    var canUndo: Bool { !changes.isEmpty }

    init(party: [String], totals: [Int], monsters: [Monster], rolls: [String: Int]) {
        precondition(!party.isEmpty || !monsters.isEmpty, "Combat needs a participant.")
        let names = party + monsters.map(\.name)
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

        var participants = party.enumerated().map { i, name in
            Combatant(name: label(name), monster: nil,
                      initiative: totals.indices.contains(i) ? totals[i] : 0, hp: 0)
        }
        let copies = Dictionary(grouping: monsters, by: \.id)
        var seen = Set<String>()
        for monster in monsters where seen.insert(monster.id).inserted {
            for member in copies[monster.id, default: []] {
                participants.append(Combatant(name: label(member.name), monster: member,
                                              initiative: rolls[member.id, default: 0], hp: member.hp))
            }
        }
        // Swift's stable sort preserves party order and contiguous species on ties.
        order = participants.sorted { $0.initiative > $1.initiative }
    }

    mutating func nextTurn() {
        turn = (turn + 1) % order.count
        if turn == 0 { round += 1 }
    }

    mutating func changeHP(id: UUID, delta: Int) {
        guard let index = order.firstIndex(where: { $0.id == id }),
              let monster = order[index].monster else { return }
        let old = order[index].hp
        // Clamp before adding so even very large amounts cannot overflow.
        let amount = min(max(delta, -old), monster.hp - old)
        guard amount != 0 else { return }
        changes.append((index, old))
        order[index].hp += amount
    }

    mutating func undoHP() {
        guard let change = changes.popLast() else { return }
        order[change.index].hp = change.hp
    }
}
