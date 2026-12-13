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
    private static func sourceTitle(_ name: String, page: Int) -> String {
        "SRD 5.2.1 · \(name) · p. \(page) · CC BY 4.0"
    }

    var sourceCredit: String? {
        isPersonal ? credits?.first?.name : Self.sourceTitle(name, page: page)
    }

    private struct PrintedStats {
        let hp: Int?
        let cr8: Int
        let details: [Entry]
        var isForm: Bool { hp == nil }
    }

    // Recover the printed values even when an older copy has a new name and ID.
    // This one-time lookup uses only the bundled catalog, never a personal profile.
    private static let printedStats: [String: PrintedStats] = {
        guard let library = try? Library.load() else { return [:] }
        var references = [String: PrintedStats]()
        for card in library.monsters {
            references[sourceTitle(card.name, page: card.page)] =
                PrintedStats(hp: card.hp, cr8: card.cr8, details: card.details)
        }
        for form in library.specialForms {
            references[sourceTitle(form.name, page: form.page)] =
                PrintedStats(hp: nil, cr8: CR.unrated, details: form.details)
        }
        return references
    }()

    static func variantDetails(_ entries: [Entry], hp: Int, cr8: Int, credit: String?) -> [Entry] {
        guard let credit, credit.hasPrefix("SRD 5.2.1 · ") else { return entries }
        let source: PrintedStats
        if let exact = printedStats[credit] {
            source = exact
        } else {
            // Only configured forms add a choice or HP total to the credit.
            let base = credit.replacingOccurrences(of: #" \([^)]+\)(?= · p\. [0-9]+ · CC BY 4\.0$)"#,
                                                   with: "", options: .regularExpression)
            guard let form = printedStats[base], form.isForm else { return entries }
            source = form
        }
        return entries.map { entry in
            // Compare both title and body. A hand-written note can use the same
            // title, and printed dice and XP should travel with the card intact.
            let printed: Bool
            switch entry.name {
            case "Hit points": printed = source.hp != hp
            case "Challenge": printed = source.cr8 != cr8
            case "Armor Class", "Initiative": printed = source.isForm
            default: return entry
            }
            guard printed, source.details.contains(entry) else { return entry }
            return Entry(name: entry.name + " (printed)", text: entry.text)
        }
    }

    // Keep the complete notice in the portable card. Each review starts from
    // the same original, so repeated keystrokes never accumulate change notes.
    func creditsFrom(_ source: Monster, notice: String?) throws -> [Entry]? {
        var history = source.credits ?? []
        if !source.isPersonal {
            guard let text = notice?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                throw BestiaryError("Open this SRD card from the bestiary to include its source notice.")
            }
            history.append(Entry(name: Self.sourceTitle(source.name, page: source.page), text: text))
        }
        guard !history.isEmpty else { return nil }
        var changes = [String]()
        if name != source.name { changes.append("name") }
        if id != source.id { changes.append("ID") }
        if kind != source.kind { changes.append("type") }
        if cr8 != source.cr8 { changes.append("CR") }
        if ac != source.ac { changes.append("AC") }
        if hp != source.hp { changes.append("HP") }
        if initiative != source.initiative || sharesInitiative != source.sharesInitiative { changes.append("initiative") }
        if speed != source.speed { changes.append("speed") }
        if abilities != source.abilities { changes.append("ability scores") }
        if tags != source.tags { changes.append("tags") }
        if details != source.details { changes.append("details") }
        if traits != source.traits { changes.append("traits") }
        if actions != source.actions { changes.append("actions") }
        if spells != source.spells { changes.append("spells") }
        if !changes.isEmpty {
            let line = "Adapted from “\(source.name)” (\(source.sourceID)) as “\(name)” (\(id))."
            history.append(Entry(name: "Changes in this version",
                                 text: line + "\nChanged " + changes.joined(separator: ", ") + "."))
        }
        return history
    }
}
