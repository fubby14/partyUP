import Foundation
import Observation

struct Entry: Codable, Equatable {
    let name: String
    let text: String
}

struct Monster: Codable, Equatable, Identifiable {
    fileprivate(set) var id: String
    let name: String
    let kind: String
    let cr8: Int
    let ac: Int
    let hp: Int
    let initiative: Int
    let speed: String
    let abilities: [Int]
    let details: [Entry]
    let traits: [Entry]
    let actions: [Entry]
    let spells: [Entry]
    let page: Int
    var tags: [String]? = nil
    var credits: [Entry]? = nil
    var sharedInitiative: Bool? = nil
    var sharesInitiative: Bool { sharedInitiative == true }

    var isPersonal: Bool { page == 0 }

    func matches(_ search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || ([name, kind, id] + (tags ?? [])).contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

extension Monster {
    // A colon is not valid in a personal Markdown ID. Keep that namespace
    // internal so both cards can be picked and rolled independently.
    fileprivate static let shadowPrefix = "srd:"
    var sourceID: String {
        !isPersonal && id.hasPrefix(Self.shadowPrefix) ? String(id.dropFirst(Self.shadowPrefix.count)) : id
    }
    var displayName: String {
        !isPersonal && id.hasPrefix(Self.shadowPrefix) ? name + " · SRD" : name
    }
    var catalogNameKey: String { name.folding(options: .caseInsensitive, locale: nil) }
}

@Observable final class Library {
    private(set) var monsters: [Monster]
    private(set) var warnings: [String] = []
    let notice: String
    let specialForms: [SpecialForm]
    private let personal: BestiaryStore?
    private let bundled: [Monster]
    private let reservedNames: Set<String>
    private let reservedIDs: Set<String>
    private var loaded = BestiaryStore.Contents()
    var myMonsters: [Monster] { monsters.filter(\.isPersonal) }

    // A plain load is intentionally SRD-only. Only the app supplies a profile.
    private init(bundled: [Monster], forms: [SpecialForm], notice: String, directory: URL?) {
        self.specialForms = forms
        self.bundled = bundled
        self.reservedNames = Set(bundled.map(\.catalogNameKey) + forms.map {
            $0.name.folding(options: .caseInsensitive, locale: nil)
        })
        self.reservedIDs = Set(bundled.map(\.id) + forms.map(\.id))
        self.monsters = bundled
        self.notice = notice
        personal = directory.map { BestiaryStore(directory: $0) }
        if let personal {
            do { merge(try personal.read()) }
            catch { warnings = ["Couldn’t read your bestiary. " + error.localizedDescription] }
        }
    }

    private func merge(_ files: BestiaryStore.Contents) {
        loaded = files
        warnings = files.warnings
        let entries = files.entries
        guard !entries.isEmpty else { monsters = bundled; return }
        // A new SRD release may add a name or ID the GM already used.
        // Only the bundled copy changes, and only for this in-memory catalog.
        let personalIDs = Set(files.byID.keys)
        let personalNames = Set(entries.map(\.catalogNameKey))
        var catalog = bundled
        for index in catalog.indices {
            let card = catalog[index]
            if personalIDs.contains(card.id) || personalNames.contains(card.catalogNameKey) {
                catalog[index].id = Monster.shadowPrefix + card.id
            }
        }
        monsters = (catalog + entries).sorted { ($0.cr8, $0.name, $0.id) < ($1.cr8, $1.name, $1.id) }
    }

    // Live previews consult the loaded catalog only. Save rechecks the disk.
    func checkAdd(_ monster: Monster) throws {
        try MonsterMarkdown.validate(monster)
        guard !reservedIDs.contains(monster.id) else {
            throw BestiaryError("An SRD card already uses this ID. Choose another ID under Advanced.")
        }
        guard !reservedNames.contains(monster.catalogNameKey) else {
            throw BestiaryError("An SRD card already uses this name. Choose a different name.")
        }
        try BestiaryStore.checkCollision(monster, against: loaded.entries + loaded.conflicts)
    }

    func add(_ monster: Monster) throws {
        guard let personal else { throw BestiaryError("Open a local profile to save a monster.") }
        try checkAdd(monster)
        var files = try personal.read()
        try BestiaryStore.checkCollision(monster, against: files.entries + files.conflicts)
        files.byID[monster.id] = try personal.insert(monster)
        merge(files)
    }

    func checkEdit(_ replacement: Monster, replacing original: Monster) throws {
        try loaded.checkEdit(replacement, replacing: original)
        try MonsterMarkdown.validate(replacement)
        // Existing cards can predate a colliding SRD entry. Keep their stable
        // IDs and names editable, while preventing any new name collision.
        if replacement.catalogNameKey != original.catalogNameKey,
           reservedNames.contains(replacement.catalogNameKey) {
            throw BestiaryError("An SRD card already uses this name. Choose a different name.")
        }
    }

    func update(_ replacement: Monster, replacing original: Monster) throws {
        try checkEdit(replacement, replacing: original)
        guard let personal, let snapshot = loaded.byID[original.id] else {
            throw BestiaryError("Open a saved personal monster before editing.")
        }
        merge(try personal.replace(replacement, replacing: snapshot))
    }

    static func load(directory: URL? = nil) throws -> Library {
        // Finder builds ship the same SRD folder as the SwiftPM resource bundle.
        let folder: URL
        if let bundled = Bundle.main.url(forResource: "SRD", withExtension: nil) {
            folder = bundled
        } else {
            folder = Bundle.module.bundleURL.appendingPathComponent("SRD")
        }
        let data = try Data(contentsOf: folder.appendingPathComponent("monsters.json"))
        let monsters = try JSONDecoder().decode([Monster].self, from: data)
        let forms = try JSONDecoder().decode([SpecialForm].self,
            from: Data(contentsOf: folder.appendingPathComponent("forms.json")))
        guard forms.allSatisfy({ $0.abilities.count == 6 && $0.page > 0 }) else { throw CocoaError(.fileReadCorruptFile) }
        let notice = try String(contentsOf: folder.appendingPathComponent("NOTICE.txt"), encoding: .utf8)
        guard !monsters.isEmpty, !notice.isEmpty, Set(monsters.map(\.id)).count == monsters.count,
              monsters.allSatisfy({ $0.hp > 0 && $0.abilities.count == 6 && $0.cr8 >= 0 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Library(bundled: monsters.sorted {
            ($0.cr8, $0.name) < ($1.cr8, $1.name)
        }, forms: forms, notice: notice, directory: directory)
    }
}

func signed(_ number: Int) -> String {
    number > 0 ? "+\(number)" : "\(number)"
}

// Keep challenge ratings as exact eighths, including mixed totals like 2 1/4.
enum CR {
    // No CR is distinct from CR 0 and cannot be a random encounter target.
    static let unrated = -1
    private static let fractions = ["", "⅛", "¼", "⅜", "½", "⅝", "¾", "⅞"]

    static func label(_ value: Int) -> String {
        if value == unrated { return "—" }
        let fraction = fractions[value % 8]
        return (value < 8 && value > 0 ? "" : String(value / 8)) + fraction
    }

    static let maximumBudget = 20 * 1600   // twenty creatures, up to CR 200 each, in eighths
    static func parseTotal(_ raw: String) -> Int? { parse(raw, limit: maximumBudget) }

    static func parse(_ raw: String, limit: Int = 1600) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // Read the suffix before normalizing slashes. Expanding 1½ to 11/2
        // would silently change a perfectly valid budget.
        if let remainder = fractions.firstIndex(of: String(text.suffix(1))) {
            let prefix = text.dropLast().trimmingCharacters(in: .whitespaces)
            guard let whole = Int(prefix.isEmpty ? "0" : prefix),
                  (0...limit / 8).contains(whole), whole * 8 + remainder <= limit else { return nil }
            return whole * 8 + remainder
        }
        if text.contains("/") || text.contains("⁄") {
            let parts = text.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "⁄" }
            let lhs = parts[0].split(whereSeparator: \.isWhitespace)
            guard parts.count == 2, (1...2).contains(lhs.count),
                  let numerator = lhs.last, let n = Int(numerator), (0...limit).contains(n),
                  let d = Int(parts[1].trimmingCharacters(in: .whitespaces)), [2, 4, 8].contains(d),
                  let whole = lhs.count == 2 ? Int(lhs[0]) : 0, (0...limit / 8).contains(whole),
                  lhs.count == 1 || n < d, whole * 8 + 8 * n / d <= limit else { return nil }
            return whole * 8 + 8 * n / d
        }
        guard let number = Double(text.replacingOccurrences(of: ",", with: ".")),
              (0...Double(limit) / 8).contains(number), (number * 8).rounded() == number * 8 else { return nil }
        return Int(number * 8)
    }

    static func input(_ value: Int) -> String {
        if value == unrated { return "none" }
        return value % 8 == 0 ? String(value / 8) : String(Double(value) / 8)
    }
}
