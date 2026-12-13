import Foundation

extension Library {
    // The picker passes an immutable card from the catalog. Combatants and their
    // current HP are deliberately outside this path. Nothing is saved here.
    func variantDraft(from source: Monster) -> MonsterDraft {
        var draft = MonsterDraft(monster: source, srdNotice: notice)
        let base = source.name.replacingOccurrences(of: #" Copy( [0-9]+)?$"#, with: "", options: .regularExpression)
        var number = 1
        repeat {
            let suffix = number == 1 ? " Copy" : " Copy \(number)"
            draft.name = String(base.prefix(120 - suffix.count)).trimmingCharacters(in: .whitespaces) + suffix
            number += 1
        } while monsters.contains { $0.name.localizedCaseInsensitiveCompare(draft.name) == .orderedSame }

        // Normally the ID follows the name through edits. Distinct names may
        // transliterate to the same slug, or the 128-byte prefix may already exist.
        draft.id = ""
        let occupied = Set(monsters.map(\.id))
        let stem = draft.automaticID
        if occupied.contains(stem) {
            var index = 2
            repeat {
                let suffix = "-\(index)"
                let prefix = String(stem.prefix(128 - suffix.count))
                draft.id = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "-")) + suffix
                index += 1
            } while occupied.contains(draft.id)
        }
        return draft
    }
}

extension Monster {
    // Keep the complete notice in the portable card. Each review starts from
    // the same original, so repeated keystrokes never accumulate change notes.
    func creditsFrom(_ source: Monster, notice: String?) throws -> [Entry]? {
        var history = source.credits ?? []
        if !source.isPersonal {
            guard let text = notice?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                throw BestiaryError("Open this SRD card from the bestiary to include its source notice.")
            }
            history.append(Entry(name: "SRD 5.2.1 · \(source.name) · p. \(source.page) · CC BY 4.0", text: text))
        }
        guard !history.isEmpty else { return nil }
        var changes = [String]()
        if name != source.name { changes.append("name") }
        if id != source.id { changes.append("ID") }
        if kind != source.kind { changes.append("type") }
        if cr8 != source.cr8 { changes.append("CR") }
        if ac != source.ac { changes.append("AC") }
        if hp != source.hp { changes.append("HP") }
        if initiative != source.initiative { changes.append("initiative") }
        if speed != source.speed { changes.append("speed") }
        if abilities != source.abilities { changes.append("ability scores") }
        if tags != source.tags { changes.append("tags") }
        if details != source.details { changes.append("details") }
        if traits != source.traits { changes.append("traits") }
        if actions != source.actions { changes.append("actions") }
        if spells != source.spells { changes.append("spells") }
        if !changes.isEmpty {
            let line = "Adapted from “\(source.name)” (\(source.id)) as “\(name)” (\(id))."
            history.append(Entry(name: "Changes in this version",
                                 text: line + "\nChanged " + changes.joined(separator: ", ") + "."))
        }
        return history
    }
}
