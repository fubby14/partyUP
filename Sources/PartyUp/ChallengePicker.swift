import SwiftUI

enum CRFilter: Hashable {
    case lowFirst, highFirst, only(Int)

    // Use the same integer eighths as the budget editor. No CR and CR 0
    // are different choices, even when an unrated personal card is present.
    func includes(_ cr8: Int) -> Bool {
        if case .only(let value) = self { return value == cr8 }
        return true
    }
}

extension Library {
    var challengeRatings: [Int] {
        Set(monsters.map(\.cr8)).filter { $0 != CR.unrated }.sorted()
    }
}

struct CatalogResults {
    let cards: [Monster]
    let forms: [SpecialForm]
    let expandForms: Bool
    var count: Int { cards.count + forms.count }

    init(_ library: Library, search: String, rating: CRFilter) {
        let matches = library.monsters.filter { rating.includes($0.cr8) && $0.matches(search) }
        // The catalog already runs low to high. A stable sort preserves
        // alphabetical order within each rating, including duplicate names.
        cards = rating == .highFirst ? matches.sorted { $0.cr8 > $1.cr8 } : matches
        forms = rating.includes(CR.unrated) ? library.specialForms.filter { $0.matches(search) } : []
        expandForms = rating == .only(CR.unrated) || !search.isEmpty
    }
}

struct ChallengePicker: View {
    let library: Library
    @Binding var rating: CRFilter

    var body: some View {
        Picker("Challenge rating", selection: $rating) {
            Text("All CRs ↑").tag(CRFilter.lowFirst)
            Text("All CRs ↓").tag(CRFilter.highFirst)
            Divider()
            Text("No CR").tag(CRFilter.only(CR.unrated))
            ForEach(library.challengeRatings, id: \.self) { value in
                Text("CR \(CR.label(value))").tag(CRFilter.only(value))
            }
        }
        .labelsHidden().pickerStyle(.menu).frame(width: 112)
        .accessibilityLabel("Challenge rating")
        .help("Choose one challenge rating, or show all from low to high (↑) or high to low (↓).")
    }
}
