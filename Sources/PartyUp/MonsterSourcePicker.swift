import SwiftUI

struct MonsterSourcePicker: View {
    let library: Library
    @Binding var search: String
    @Binding var rating: CRFilter
    @Binding var selection: String?
    let back: () -> Void
    let choose: (Monster) -> Void
    @FocusState private var searching: Bool

    private func searchResults() -> (matches: CatalogResults, current: Monster?) {
        let results = CatalogResults(library, search: search, rating: rating)
        return (results, results.cards.first { $0.id == selection } ?? results.cards.first)
    }

    private func chooseCurrent() {
        // Keyboard shortcuts can outlive the render that installed them.
        if let current = searchResults().current { choose(current) }
    }

    var body: some View {
        let (results, current) = searchResults()
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Heading("Start from an Existing Monster", 26)
                Spacer()
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Button("Use This Monster", action: chooseCurrent)
                    .prominent().keyboardShortcut(.return, modifiers: .command)
                    .disabled(current == nil)
            }
            HStack(alignment: .top, spacing: 14) {
                browser(results, current: current)
                    .padding(14).frame(width: 403).inkPanel()
                if let current {
                    MonsterCard(monster: current, name: current.displayName, hp: current.hp)
                        .id(current.id)
                } else if !results.forms.isEmpty {
                    InkPlaceholder(title: "Choose a form", systemImage: "slider.horizontal.3",
                                   detail: "Select Configure to set the values for this encounter and inspect the card.")
                        .inkPanel()
                } else {
                    InkPlaceholder(title: "No matching monsters", systemImage: "magnifyingglass",
                                   detail: "Try another search or choose All CRs.")
                        .inkPanel()
                }
            }
            Text("You’ll edit a copy. The original stays in your bestiary.")
                .foregroundStyle(Ink.muted).font(Ink.info(14))
        }
        .onAppear { searching = true }
        .padding(18).frame(width: 900, height: 550)
        .background(Ink.canvas).inkTheme()
    }

    private func browser(_ results: CatalogResults, current: Monster?) -> some View {
        let forms = SpecialFormRows(forms: results.forms, showAll: results.expandForms,
                                    action: "Use This Monster", use: choose)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField("Name, kind, tag or ID", text: $search)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .accessibilityLabel("Search monsters")
                    .focused($searching)
                    .onSubmit { chooseCurrent() }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.downArrow) { move(1) }
                if !search.isEmpty {
                    Button {
                        search = ""
                        searching = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.muted)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear search").help("Clear search")
                }
                ChallengePicker(library: library, rating: Binding(get: { rating }, set: { next in
                    // Reversing the list should reveal the new first card.
                    if next != rating && (next == .lowFirst || next == .highFirst) { selection = nil }
                    rating = next
                }))
            }
            let count = results.count
            Eyebrow(count == 1 ? "1 monster" : "\(count) monsters")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 5) {
                        if rating != .highFirst { forms }
                        ForEach(results.cards) { monster in
                            row(monster, selected: monster.id == current?.id)
                        }
                        if rating == .highFirst { forms }
                    }.padding(.trailing, 4)
                }
                .onChange(of: current?.id, initial: true) { _, id in
                    if selection != id { selection = id }
                    if let id { proxy.scrollTo(id) }
                }
                .onChange(of: search) { _, _ in
                    // Clearing a filter can move the same selection far down the list.
                    if let current { proxy.scrollTo(current.id) }
                }
            }.id(rating)
        }
    }

    private func move(_ offset: Int) -> KeyPress.Result {
        let (results, current) = searchResults()
        guard let index = results.cards.firstIndex(where: { $0.id == current?.id }) else { return .ignored }
        if results.cards.indices.contains(index + offset) { selection = results.cards[index + offset].id }
        return .handled
    }

    private func row(_ monster: Monster, selected: Bool) -> some View {
        let source = monster.isPersonal ? "My monsters" : "SRD"
        return Button {
            selection = monster.id
        } label: {
            HStack(spacing: 12) {
                Text("CR \(CR.label(monster.cr8))").font(Ink.label(13))
                    .frame(minWidth: 57, minHeight: 26)
                    .foregroundStyle(selected ? Ink.pink : Ink.text)
                    .background(selected ? Ink.canvas : Ink.control, in: RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 4) {
                    Text(monster.displayName).font(Ink.name()).lineLimit(2)
                        .foregroundStyle(selected ? Ink.onPink : Ink.text)
                    Text("\(source) · AC \(monster.ac) · \(monster.hp) HP")
                        .font(Ink.info(14)).foregroundStyle(selected ? Ink.onPink : Ink.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(selected ? Ink.pink : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(monster.name) · \(monster.kind) · \(monster.id)")
    }
}
