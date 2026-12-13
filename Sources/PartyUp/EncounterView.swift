import SwiftUI

struct EncounterView: View {
    let table: Table
    let library: Library
    @Bindable var draft: Draft
    @State private var inspect: Monster?
    @State private var confirmReset = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var random: Bool { draft.mode == .random }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Button { table.end() } label: { Label("Home", systemImage: "chevron.left") }
                Heading(random ? "Random encounter" : "Custom encounter")
                Spacer()
                if random || !draft.picked.isEmpty {
                    Button("Start Over…") { confirmReset = true }
                        .confirmationDialog(random ? "Reset the budget, remove all pins and roll a new encounter?" :
                                                "Clear this lineup and start a new encounter?",
                                            isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("Start Over", role: .destructive) {
                                table.startOver(draft.mode, library: library)
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
                Button("Roll Initiative") { table.prepare() }.prominent().disabled(!draft.ready)
            }
            HStack(alignment: .top, spacing: 18) {
                if random { constraints } else { catalog }
                preview
            }
        }
        .sheet(item: $inspect) { monster in
            VStack(alignment: .trailing, spacing: 12) {
                MonsterCard(monster: monster, name: monster.displayName, hp: monster.hp)
                HStack {
                    if monster.isPersonal { ExportMonsterButton(monster: monster) }
                    Spacer()
                    Button("Done") { inspect = nil }.prominent().keyboardShortcut(.defaultAction)
                }
            }.padding(18).frame(width: 550, height: 570).background(Ink.canvas).inkTheme()
        }
    }

    private var catalog: some View {
        let results = CatalogResults(library, search: draft.catalogSearch, rating: draft.catalogRating)
        let forms = SpecialFormRows(forms: results.forms, showAll: results.expandForms, action: "Add to Lineup") {
            draft.adjust($0, by: 1)
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Heading("Bestiary", 23).fixedSize()
                Spacer(minLength: 16)
                TextField("Name, type or tag", text: $draft.catalogSearch)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 245)
                ChallengePicker(library: library, rating: $draft.catalogRating)
            }
            Ink.gap
            if results.count == 0 {
                InkPlaceholder(title: "No creatures found", systemImage: "magnifyingglass",
                               detail: "Try another search or choose All CRs.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if draft.catalogRating != .highFirst { forms }
                        ForEach(results.cards) { monster in
                            HStack(spacing: 10) {
                                crBadge(monster)
                                cardLink(monster)
                                Spacer()
                                counter(monster)
                            }.padding(.vertical, 10)
                            Ink.gap
                        }
                        if draft.catalogRating == .highFirst { forms }
                    }.padding(.horizontal, 4)
                }.id(draft.catalogRating)
            }
        }.padding(20).frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity).inkPanel()
    }

    private var constraints: some View {
        VStack(alignment: .leading, spacing: 18) {
            Heading("Roll a lineup", 24)
            Ink.gap
            HStack {
                Text("Creatures").font(Ink.label(15))
                Spacer()
                Stepper("\(draft.count)", value: $draft.count, in: 1...20)
                    .fixedSize().accessibilityLabel("Creature count")
            }
            HStack {
                Text("Total CR").font(Ink.label(15))
                Spacer()
                TextField("3", text: $draft.target).accessibilityLabel("Total CR").controlSize(.large)
                    .multilineTextAlignment(.trailing).frame(width: 96).onSubmit { draft.roll(library.monsters) }
            }
            Text("Add the creatures’ challenge ratings together. Unrated forms are available in custom encounters.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            Button { draft.roll(library.monsters) } label: {
                Label(draft.ready ? (draft.pins.isEmpty ? "Reroll" : "Reroll the Rest") : "Preview Encounter",
                      systemImage: "dice")
            }.prominent()
            if let message = draft.message {
                Text(message).foregroundStyle(Ink.warning).fixedSize(horizontal: false, vertical: true)
                if !draft.ready, !suggestions.isEmpty {
                    HStack {
                        Text("Try CR").foregroundStyle(Ink.muted)
                        ForEach(suggestions, id: \.self) { amount in
                            Button(CR.label(amount)) {
                                draft.target = CR.input(amount)
                                draft.roll(library.monsters)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .onChange(of: draft.target) { _, _ in if !draft.ready { draft.message = nil } }
        .onChange(of: draft.count) { _, _ in draft.message = nil }
        .padding(22).frame(width: 340).frame(maxHeight: .infinity).inkPanel()
    }

    private var suggestions: [Int] {
        let near = CR.parseTotal(draft.target) ?? 24
        return Array(EncounterBuilder.targets(bestiary: library.monsters, count: draft.count, kept: draft.kept)
            .sorted { abs($0 - near) < abs($1 - near) }.prefix(3)).sorted()
    }

    private var lineupSummary: String {
        let count = draft.picked.count
        let label = "\(count) " + (count == 1 ? "creature" : "creatures")
        if draft.unratedCount == 0 { return label + " · Total CR " + CR.label(draft.total) }
        if draft.unratedCount == count { return label + " · No CR" }
        return label + " · CR " + CR.label(draft.total) + " + \(draft.unratedCount) unrated"
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Heading(random ? "Preview" : "Lineup", 23)
                Spacer()
                if random && !draft.pins.isEmpty {
                    Button("Unpin All") { draft.pins.removeAll(); draft.message = nil }
                }
            }
            Text(lineupSummary)
                .font(Ink.label(14)).padding(.horizontal, 7).padding(.vertical, 4).pinkLabel()
            Ink.gap
            if draft.picked.isEmpty {
                InkPlaceholder(title: "Choose creatures", systemImage: "plus.circle",
                               detail: "Use + in the bestiary to add a creature. Select a name to read its card.")
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        if random {
                            ForEach(draft.picked.indices, id: \.self) { i in
                                let monster = draft.picked[i]
                                HStack(spacing: 12) {
                                    crBadge(monster)
                                    cardLink(monster)
                                    Spacer()
                                    Button {
                                        if !draft.pins.insert(i).inserted { draft.pins.remove(i) }
                                        draft.message = nil
                                    } label: {
                                        let pinned = draft.pins.contains(i)
                                        Label {
                                            Text(pinned ? "Kept" : "Keep")
                                        } icon: {
                                            Image(systemName: pinned ? "pin.fill" : "pin")
                                                .animation(reduceMotion ? nil : InkMotion.spring) { pin in
                                                    pin.rotationEffect(.degrees(pinned || reduceMotion ? 0 : 22 * InkMotion.intensity),
                                                                       anchor: .bottom)
                                                }
                                        }
                                            .frame(width: 66, height: 21)
                                            .foregroundStyle(pinned ? Ink.onPink : Ink.text)
                                            .background(pinned ? Ink.pink : .clear, in: RoundedRectangle(cornerRadius: 4))
                                    }.accessibilityLabel("\(draft.pins.contains(i) ? "Unpin" : "Keep") \(monster.name)")
                                }.padding(.vertical, 12)
                                Ink.gap
                            }
                        } else {
                            ForEach(draft.groups) { monster in
                                HStack {
                                    cardLink(monster)
                                    Spacer()
                                    counter(monster)
                                }.padding(.vertical, 10)
                                Ink.gap
                            }
                        }
                    }.padding(.horizontal, 4)
                }
            }
            if random {
                Text(draft.ready ? "Keep a creature to include it in the next roll." : "Showing the last roll. Preview the new settings to continue.")
                    .foregroundStyle(draft.ready ? Ink.muted : Ink.warning)
            }
        }
        .padding(20).frame(minWidth: 345, maxWidth: .infinity, maxHeight: .infinity).inkPanel()
    }

    func crBadge(_ monster: Monster) -> some View {
        Text("CR \(CR.label(monster.cr8))").font(Ink.label(13)).frame(width: 52, height: 25)
            .pinkLabel()
    }

    func cardLink(_ monster: Monster) -> some View {
        Button { inspect = monster } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(monster.displayName).font(Ink.name())
                Text("AC \(monster.ac) · \(monster.hp) HP").font(Ink.info(14)).foregroundStyle(Ink.muted)
            }
        }.buttonStyle(.plain).help("View \(monster.name) card")
    }

    func counter(_ monster: Monster) -> some View {
        let n = draft.quantity(monster)
        return HStack(spacing: 6) {
            Button { draft.adjust(monster, by: -1) } label: { Image(systemName: "minus") }
                .disabled(n == 0).accessibilityLabel("Remove \(monster.name)")
            Text("\(n)").frame(minWidth: 22)
            Button { draft.adjust(monster, by: 1) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add \(monster.name)")
        }
    }
}
