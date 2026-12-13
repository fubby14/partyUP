import SwiftUI

// Keep incomplete edits (e.g. a lone minus sign) out of the playable model.
struct MonsterDraft: Equatable {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        var name = ""
        var text = ""

        var entry: Entry {
            Entry(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                  text: text.trimmingCharacters(in: CharacterSet(charactersIn: "\n")))
        }
    }

    static let scoreNames = ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
    var name = ""
    var id = ""
    var cr = "1/2"
    var hp = "10"
    var ac = "12"
    var initiative = "0"
    var kind = "Creature"
    var speed = "30 ft."
    var tags = ""
    var abilities = Array(repeating: "10", count: 6)
    var details: [Item] = []
    var traits: [Item] = []
    var actions: [Item] = []
    var spells: [Item] = []
    // Retain a value snapshot for credits, independent of every editable field.
    private var original: Monster?
    private var srdNotice: String?

    init() {}

    init(monster: Monster, srdNotice: String? = nil) {
        func items(_ entries: [Entry]) -> [Item] { entries.map { Item(name: $0.name, text: $0.text) } }
        original = monster
        self.srdNotice = srdNotice
        name = monster.name
        id = monster.id
        cr = [1: "1/8", 2: "1/4", 4: "1/2"][monster.cr8] ?? CR.input(monster.cr8)
        hp = String(monster.hp)
        ac = String(monster.ac)
        initiative = monster.sharesInitiative ? "shared" : signed(monster.initiative)
        kind = monster.kind
        speed = monster.speed
        tags = monster.tags?.map {
            $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ",", with: "\\,")
        }.joined(separator: ", ") ?? ""
        abilities = monster.abilities.map(String.init)
        details = items(monster.details)
        traits = items(monster.traits)
        actions = items(monster.actions)
        spells = items(monster.spells)
    }

    var automaticID: String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let ascii = latin.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let slug = ascii.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
            .joined(separator: "-")
        // Keep symbol-only names usable, with a stable ID as the preview refreshes.
        let suffix = String((slug.isEmpty ?
            name.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-") : slug).prefix(122))
        return "local/" + suffix.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    // Imported tag names may themselves include commas and backslashes.
    private var tagList: [String]? {
        var parts = [""]
        var rest = tags[...]
        while let ch = rest.popFirst() {
            if ch == "," {
                parts.append("")
            } else if ch == "\\", rest.first == "\\" || rest.first == "," {
                parts[parts.count - 1].append(rest.removeFirst())
            } else {
                parts[parts.count - 1].append(ch)
            }
        }
        let values = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return values.isEmpty ? nil : values
    }

    private struct InputError: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    func makeMonster() throws -> Monster {
        func trim(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func integer(_ value: String, _ label: String) throws -> Int {
            guard let n = Int(trim(value).replacingOccurrences(of: "−", with: "-")) else {
                throw InputError("Enter a whole number for \(label).")
            }
            return n
        }
        guard !trim(name).isEmpty else { throw InputError("Give the creature a name.") }
        guard let eighths = trim(cr).lowercased() == "none" ? CR.unrated : CR.parse(cr) else {
            throw InputError("Enter none or a CR from 0 to 200 in eighths, such as 1/2, 1.25 or 3.")
        }
        guard abilities.count == Self.scoreNames.count else { throw InputError("Enter all six ability scores.") }
        let scores = try zip(abilities, Self.scoreNames).map { try integer($0.0, $0.1) }
        let shared = trim(initiative).lowercased() == "shared"
        let maximum = try integer(hp, "HP")
        let notes = Monster.variantDetails(details.map(\.entry), hp: maximum, cr8: eighths, credit: original?.sourceCredit)
        var monster = try Monster(
            id: trim(id).isEmpty ? automaticID : trim(id), name: trim(name), kind: trim(kind),
            cr8: eighths, ac: integer(ac, "AC"), hp: maximum,
            initiative: shared ? 0 : integer(initiative, "the initiative bonus"), speed: trim(speed), abilities: scores,
            details: notes, traits: traits.map(\.entry),
            actions: actions.map(\.entry), spells: spells.map(\.entry),
            page: 0, tags: tagList, sharedInitiative: shared ? true : nil
        )
        if let original {
            monster.credits = try monster.creditsFrom(original, notice: srdNotice)
        }
        try MonsterMarkdown.validate(monster)
        return monster
    }
}

struct MonsterForm: View {
    @Binding var draft: MonsterDraft
    var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                field("Name", $draft.name, "Creature name", font: Ink.name(19))
                HStack(spacing: 10) {
                    field("CR", $draft.cr, "1/2").help("A whole or fractional rating, or none for a custom-only creature")
                    field("HP", $draft.hp, "10")
                    field("AC", $draft.ac, "12")
                    field("Initiative", $draft.initiative, "+0").help("Initiative bonus or shared to follow a summoner")
                }
                HStack(alignment: .top, spacing: 10) {
                    field("Kind", $draft.kind, "Creature", wrap: true)
                    field("Speed", $draft.speed, "30 ft.", wrap: true)
                }
                field("Tags", $draft.tags, "Separate tags with commas")
                    .help("Use \\, for a comma inside a tag.")
                HStack(spacing: 7) {
                    ForEach(MonsterDraft.scoreNames.indices, id: \.self) { index in
                        field(MonsterDraft.scoreNames[index], $draft.abilities[index], "10")
                    }
                }
                EntrySection(title: "Actions", singular: "action", items: $draft.actions)
                EntrySection(title: "Traits", singular: "trait", items: $draft.traits)
                EntrySection(title: "Spells", singular: "spell", items: $draft.spells)
                EntrySection(title: "Details", singular: "detail", items: $draft.details)
                if !editing {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            field("ID", $draft.id, draft.name.isEmpty ? "local/creature-name" : draft.automaticID)
                            Text("Leave blank to use the name, or enter a unique ID like lantern-wood/bell-hound.")
                                .font(Ink.info(13)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 6)
                    } label: {
                        Text("Advanced").font(Ink.name())
                    }
                }
            }.padding(5)
        }
    }

    private func field(_ label: String, _ value: Binding<String>, _ hint: String,
                       font: Font = Ink.info(), wrap: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Eyebrow(label)
            TextField(hint, text: value, axis: wrap ? .vertical : .horizontal)
                .lineLimit(1...(wrap ? 3 : 1)).accessibilityLabel(label)
                .textFieldStyle(.roundedBorder).font(font).controlSize(.large)
        }.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}

private struct EntrySection: View {
    let title: String
    let singular: String
    @Binding var items: [MonsterDraft.Item]
    @State private var expanded = false
    @FocusState private var editing: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .bold)).frame(width: 13).foregroundStyle(Ink.pink)
                        Text(title).font(Ink.name(19))
                        Text(String(items.count)).font(Ink.info(13)).foregroundStyle(Ink.muted)
                        Spacer()
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
                Button {
                    let new = MonsterDraft.Item()
                    items.append(new)
                    expanded = true
                    editing = new.id
                } label: {
                    Label("Add", systemImage: "plus")
                }.accessibilityLabel("Add \(singular)")
            }
            if expanded {
                if items.isEmpty {
                    Text("Use Add to start this section.").font(Ink.info(13)).foregroundStyle(Ink.muted)
                }
                ForEach($items) { $item in
                    let id = item.id
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            TextField("Title", text: $item.name).font(Ink.name(17))
                                .focused($editing, equals: id).accessibilityLabel("\(singular) title")
                            Button { items.removeAll { $0.id == id } } label: {
                                Image(systemName: "minus.circle")
                            }.accessibilityLabel("Remove \(singular) \(item.name)")
                        }
                        TextField("Description", text: $item.text, axis: .vertical)
                            .lineLimit(2...8).font(Ink.info(14)).accessibilityLabel("\(singular) description")
                    }.padding(10).inkPanel(Ink.tile)
                }
            }
        }
    }
}
