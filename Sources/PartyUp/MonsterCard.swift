import SwiftUI

struct MonsterCard: View {
    let monster: Monster
    let name: String
    let hp: Int
    @State private var tab = 0
    @State private var showingCredits = false
    @State private var spellIndex: Int?
    private let scores = ["STR","DEX","CON","INT","WIS","CHA"]

    init(monster: Monster, name: String, hp: Int, initialTab: Int = 0) {
        self.monster = monster
        self.name = name
        self.hp = hp
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Heading(name, 28).lineLimit(2).help(name)
                Spacer()
                Text("CR \(CR.label(monster.cr8))").font(Ink.label(14)).padding(.horizontal, 10).padding(.vertical, 5).pinkLabel()
            }
            Text(monster.kind).lineLimit(2).help(monster.kind).foregroundStyle(Ink.muted).padding(.top, -9)
            HStack(alignment: .top, spacing: 22) {
                stat("AC", String(monster.ac))
                stat("HP", "\(hp)/\(monster.hp)")
                stat("Speed", monster.speed)
                Spacer(minLength: 0)
            }
            Ink.gap
            HStack(spacing: 0) {
                ForEach(scores.indices, id: \.self) { i in
                    let score = monster.abilities[i]
                    let mod = Int(floor(Double(score - 10) / 2))
                    VStack(spacing: 4) {
                        Eyebrow(scores[i])
                        Text("\(score) (\(signed(mod)))").font(Ink.info(14))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 0) {
                segment(monster.traits.isEmpty ? "Actions" : "Actions & traits", 0)
                if !monster.spells.isEmpty { segment("Spells (\(monster.spells.count))", 1) }
                segment("Details", 2)
            }
            .onChange(of: monster.spells.isEmpty) { _, empty in if empty && tab == 1 { tab = 0 } }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityElement(children: .contain).accessibilityLabel("Card section")
            if tab == 1 && monster.spells.count > 1 {
                Menu {
                    Button("All spells") { spellIndex = nil }
                    ForEach(monster.spells.indices, id: \.self) { i in
                        Button(monster.spells[i].name) { spellIndex = i }
                    }
                } label: {
                    if let index = spellIndex, monster.spells.indices.contains(index) {
                        Text(monster.spells[index].name)
                    } else {
                        Text("All spells")
                    }
                }.accessibilityLabel("Choose a spell")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch tab {
                    case 1:
                        if let index = spellIndex, monster.spells.indices.contains(index) {
                            entries([monster.spells[index]])
                        } else { entries(monster.spells) }
                    case 2:
                        entry("Initiative", monster.sharesInitiative ? "Shares the caster’s initiative" : signed(monster.initiative))
                        if let tags = monster.tags { entry("Tags", tags.joined(separator: ", ")) }
                        entries(monster.details)
                    default:
                        if monster.actions.isEmpty && monster.traits.isEmpty {
                            Text(monster.isPersonal ? "No actions or traits recorded." : "No actions or traits are printed for this creature. See Details.")
                                .foregroundStyle(Ink.muted)
                        }
                        entries(monster.actions)
                        if !monster.traits.isEmpty {
                            Ink.gap
                            Eyebrow("Traits")
                            entries(monster.traits)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8).padding(.bottom, 8).textSelection(.enabled)
            }.id(tab == 1 ? (spellIndex ?? -1) + 10 : tab)
            .onChange(of: monster.id) { _, _ in spellIndex = nil }
            if let credits = monster.credits, let first = credits.first {
                HStack(spacing: 8) {
                    Text(first.name).font(Ink.info(12)).foregroundStyle(Ink.muted)
                        .lineLimit(1).truncationMode(.middle).help(first.name)
                    Spacer(minLength: 0)
                    Button { showingCredits = true } label: {
                        Label("Credits", systemImage: "book.closed").font(Ink.label(13)).foregroundStyle(Ink.pink)
                    }
                    .buttonStyle(.plain).fixedSize().help("View sources and changes")
                    .popover(isPresented: $showingCredits) {
                        MonsterCredits(entries: credits)
                    }
                }
            } else if monster.isPersonal {
                Text("My bestiary · \(monster.id)").lineLimit(1).truncationMode(.middle)
                    .font(Ink.info(12)).foregroundStyle(Ink.muted).help(monster.id)
            } else {
                Text("SRD 5.2.1 · p. \(monster.page) · Adapted · CC BY 4.0")
                    .font(Ink.info(12)).foregroundStyle(Ink.muted)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .inkPanel()
    }

    private func segment(_ label: String, _ index: Int) -> some View {
        Button { tab = index } label: {
            Text(label).font(Ink.label(13)).lineLimit(1).minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(tab == index ? Ink.onPink : Ink.text)
                .background(tab == index ? Ink.pink : Ink.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == index ? .isSelected : [])
        .onKeyPress(.leftArrow) { tab = tab == 2 && !monster.spells.isEmpty ? 1 : 0; return .handled }
        .onKeyPress(.rightArrow) { tab = tab == 0 && !monster.spells.isEmpty ? 1 : 2; return .handled }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Eyebrow(label)
            Text(value).font(Ink.label(17)).lineLimit(2).help(value)
        }.fixedSize(horizontal: label != "Speed", vertical: true)
    }

    private func entries(_ items: [Entry]) -> some View {
        ForEach(items.indices, id: \.self) { index in
            entry(items[index].name, items[index].text)
        }
    }

    private func entry(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Ink.name(18)).foregroundStyle(Ink.text)
            Text(body).font(Ink.info(15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MonsterCredits: View {
    let entries: [Entry]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Sources & changes", 23)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(entries.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: entries[index].name).font(Ink.name(17))
                            Text(verbatim: entries[index].text).font(Ink.info(14))
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 9).textSelection(.enabled)
            }
        }
        .padding(20).frame(width: 460, height: 390).background(Ink.surface).inkTheme()
    }
}
