import Foundation
import Observation

struct Entry: Codable, Equatable {
    let name: String
    let text: String
}

struct Monster: Codable, Equatable, Identifiable {
    let id: String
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

    var isPersonal: Bool { page == 0 }

    func matches(_ search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || ([name, kind, id] + (tags ?? [])).contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

@Observable final class Library {
    private(set) var monsters: [Monster]
    private(set) var warnings: [String] = []
    let notice: String
    private let personal: BestiaryStore?
    private let bundled: [Monster]
    var myMonsters: [Monster] { monsters.filter(\.isPersonal) }

    // A plain load is intentionally SRD-only. Only the app supplies a profile.
    private init(bundled: [Monster], notice: String, directory: URL?) {
        self.bundled = bundled
        self.monsters = bundled
        self.notice = notice
        personal = directory.map { BestiaryStore(directory: $0) }
        if let personal {
            do { merge(try personal.read(alongside: bundled)) }
            catch { warnings = ["Couldn’t read your bestiary. " + error.localizedDescription] }
        }
    }

    private func merge(_ files: BestiaryStore.Contents) {
        monsters = (bundled + files.entries).sorted { ($0.cr8, $0.name) < ($1.cr8, $1.name) }
        warnings = files.warnings
    }

    func add(_ monster: Monster) throws {
        guard let personal else { throw BestiaryError("Open a local profile to save a monster.") }
        try MonsterMarkdown.validate(monster)
        try BestiaryStore.checkCollision(monster, against: monsters)
        var files = try personal.read(alongside: bundled)
        try BestiaryStore.checkCollision(monster, against: bundled + files.entries)
        try personal.insert(monster)
        files.entries.append(monster)
        merge(files)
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
        let notice = try String(contentsOf: folder.appendingPathComponent("NOTICE.txt"), encoding: .utf8)
        guard !monsters.isEmpty, !notice.isEmpty, Set(monsters.map(\.id)).count == monsters.count,
              monsters.allSatisfy({ $0.hp > 0 && $0.abilities.count == 6 && $0.cr8 >= 0 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Library(bundled: monsters.sorted {
            ($0.cr8, $0.name) < ($1.cr8, $1.name)
        }, notice: notice, directory: directory)
    }
}

func signed(_ number: Int) -> String {
    number > 0 ? "+\(number)" : "\(number)"
}

// Keep challenge ratings as exact eighths, including mixed totals like 2 1/4.
enum CR {
    static func label(_ value: Int) -> String {
        let fraction = ["", "⅛", "¼", "⅜", "½", "⅝", "¾", "⅞"][value % 8]
        return (value < 8 && value > 0 ? "" : String(value / 8)) + fraction
    }

    static func parse(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 2, let n = Int(parts[0]), let d = Int(parts[1]),
           (0...1600).contains(n), [2,4,8].contains(d), 8 * n / d <= 1600 {
            return 8 * n / d
        }
        guard let number = Double(text.replacingOccurrences(of: ",", with: ".")),
              (0...200).contains(number), (number * 8).rounded() == number * 8 else { return nil }
        return Int(number * 8)
    }

    static func input(_ value: Int) -> String {
        value % 8 == 0 ? String(value / 8) : String(Double(value) / 8)
    }
}
