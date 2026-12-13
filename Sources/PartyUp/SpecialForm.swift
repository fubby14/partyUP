import SwiftUI

/// Printed, unranked stat blocks. These keep their formulas until an encounter
/// supplies the spell slot, chosen form or summoner's actual HP maximum.
struct SpecialForm: Decodable, Identifiable {
    let id, name, kind, ac, hp, speed: String
    let initiative: Int?
    let abilities: [Int]
    let details, actions, traits, spells: [Entry]
    let page: Int

    var baseLevel: Int? {
        switch id {
        case "animated-object", "draconic-spirit": return 5
        case "otherworldly-steed": return 2
        case "giant-insect": return 4
        default: return nil
        }
    }

    var choices: [String] {
        switch id {
        case "animated-object": return ["Medium", "Tiny", "Small", "Large", "Huge"]
        case "otherworldly-steed": return ["Celestial", "Fey", "Fiend"]
        case "giant-insect": return ["Centipede", "Spider", "Wasp"]
        case "draconic-spirit": return ["Acid", "Cold", "Fire", "Lightning", "Poison"]
        default: return []
        }
    }

    var choiceTitle: String {
        if id == "draconic-spirit" { return "Shared resistance" }
        return id == "animated-object" ? "Size" : "Form"
    }

    var origin: String { spells.first?.name ?? "Deck of Many Things · Skull" }

    func matches(_ search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || ([name, id, kind, origin] + choices).contains { $0.localizedCaseInsensitiveContains(query) }
    }

    func resolve(level: Int, choice: String, summonerHP: Int?) -> Monster? {
        if let minimum = baseLevel {
            guard (minimum...9).contains(level), choices.contains(choice) else { return nil }
        }
        let armor: Int, maximum: Int, note: String, key: String
        var resolvedSpeed = speed
        var resolvedKind = kind
        switch id {
        case "animated-object":
            armor = 15
            maximum = choice == "Huge" ? 40 : (choice == "Large" ? 20 : 10)
            resolvedKind = choice + " Construct"
        case "otherworldly-steed":
            armor = 10 + level
            maximum = 5 + 10 * level
            resolvedKind = "Large " + choice
            resolvedSpeed = level >= 4 ? "60 ft., Fly 60 ft." : "60 ft."
        case "giant-insect":
            armor = 11 + level
            maximum = 30 + 10 * (level - 4)
            resolvedSpeed = "40 ft., Climb 40 ft." + (choice == "Wasp" ? ", Fly 40 ft." : "")
        case "draconic-spirit":
            armor = 14 + level
            maximum = 50 + 10 * (level - 5)
        case "avatar-of-death":
            guard let summonerHP, summonerHP >= 2 else { return nil }
            armor = 20
            maximum = summonerHP / 2
        default: return nil
        }
        if baseLevel != nil {
            note = "\(origin) · Level \(level) · \(choiceTitle) · \(choice)"
            key = "\(choice.lowercased())-\(level)"
        } else {
            guard let summonerHP else { return nil }
            note = "\(origin) · Summoner maximum \(summonerHP) HP"
            key = String(summonerHP)
        }
        // Keep all conditional text on the card, including the other options.
        // Never use a personal ID, even if the GM already has a card of this name.
        let label = baseLevel == nil ? "\(name) (\(maximum) HP)" : "\(name) (\(choice), L\(level))"
        var context = [Entry(name: "Configuration", text: note)]
        if resolvedSpeed != speed { context.append(Entry(name: "Speed by form", text: speed)) }
        return Monster(id: "form:\(id):\(key)", name: label, kind: resolvedKind,
                       cr8: CR.unrated, ac: armor, hp: maximum, initiative: initiative ?? 0,
                       speed: resolvedSpeed, abilities: abilities, details: context + details,
                       traits: traits, actions: actions, spells: spells, page: page,
                       sharedInitiative: initiative == nil ? true : nil)
    }
}

/// Shared section in the custom lineup browser and the copy picker.
struct SpecialFormRows: View {
    let forms: [SpecialForm]
    let showAll: Bool
    let action: String
    let use: (Monster) -> Void
    @State private var expanded = false
    @State private var configuring: SpecialForm?

    var body: some View {
        if !forms.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                if !showAll {
                    Button { expanded.toggle() } label: {
                        HStack {
                            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            Text("Special forms (\(forms.count))").font(Ink.label(14))
                            Spacer()
                            Text("No CR").font(Ink.info(13))
                        }.foregroundStyle(Ink.pink).padding(.vertical, 7).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if expanded || showAll {
                    ForEach(forms) { form in
                        Button { configuring = form } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(form.name).font(Ink.name(17))
                                    Text("No CR · " + form.origin).font(Ink.info(13)).foregroundStyle(Ink.muted)
                                }
                                Spacer()
                                Text("Configure").font(Ink.label(13)).foregroundStyle(Ink.pink)
                            }.padding(10).inkPanel(Ink.tile).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            .sheet(item: $configuring) { form in
                FormSetup(form: form, action: action, cancel: { configuring = nil }) { result in
                    configuring = nil
                    use(result)
                }
            }
        }
    }
}

struct FormSetup: View {
    let form: SpecialForm
    let action: String
    let cancel: () -> Void
    let use: (Monster) -> Void
    @State private var level: Int
    @State private var choice: String
    @State private var hp = ""

    init(form: SpecialForm, action: String, cancel: @escaping () -> Void, use: @escaping (Monster) -> Void) {
        self.form = form
        self.action = action
        self.cancel = cancel
        self.use = use
        _level = State(initialValue: form.baseLevel ?? 0)
        _choice = State(initialValue: form.choices.first ?? "")
    }

    private var configured: Monster? {
        form.resolve(level: level, choice: choice, summonerHP: Int(hp))
    }

    var body: some View {
        let monster = configured
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Heading(form.name, 26)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(action) { if let live = configured { use(live) } }.prominent()
                    .keyboardShortcut(.return, modifiers: .command).disabled(monster == nil)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 17) {
                    Text(form.origin).font(Ink.name(19))
                    if let minimum = form.baseLevel {
                        Picker("Spell level", selection: $level) {
                            ForEach(minimum...9, id: \.self) { Text(String($0)).tag($0) }
                        }
                        Picker(form.choiceTitle, selection: $choice) {
                            ForEach(form.choices, id: \.self) { Text($0).tag($0) }
                        }
                    } else {
                        TextField("Summoner’s maximum HP", text: $hp).controlSize(.large)
                    }
                    Eyebrow("Printed formulas")
                    Text("AC · " + form.ac)
                    Text("HP · " + form.hp)
                    Text(form.initiative.map { "Initiative " + signed($0) } ?? "Shares the caster’s initiative. Choose the caster during initiative setup.")
                    Spacer()
                    Text("No challenge rating. Available in custom encounters only.").foregroundStyle(Ink.muted)
                }.fixedSize(horizontal: false, vertical: false)
                    .padding(18).frame(width: 310).frame(maxHeight: .infinity, alignment: .topLeading).inkPanel()
                if let monster {
                    MonsterCard(monster: monster, name: monster.name, hp: monster.hp)
                } else {
                    InkPlaceholder(title: "Summoner’s HP", systemImage: "heart",
                                   detail: "Enter a whole number of at least 2. Half the maximum rounds down.").inkPanel()
                }
            }
        }.padding(18).frame(width: 860, height: 535).background(Ink.canvas).inkTheme()
    }
}
