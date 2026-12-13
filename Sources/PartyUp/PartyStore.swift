import Foundation

struct PartyMember: Codable, Equatable {
    let name: String
    var bonus: Int = 0

    static func parseBonus(_ text: String) -> Int? {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty { return 0 }
        guard let bonus = Int(token.replacingOccurrences(of: "−", with: "-")),
              bonus <= Int.max - 20 else { return nil }
        return bonus
    }
}

struct PartyStore {
    let url: URL

    static var local: PartyStore {
        let fm = FileManager.default
        let directory: URL
        if ProcessInfo.processInfo.arguments.contains("--playtest") {
            directory = fm.temporaryDirectory.appendingPathComponent("PartyUp-Playtest", isDirectory: true)
        } else {
            directory = URL.applicationSupportDirectory.appendingPathComponent("Party Up", isDirectory: true)
        }
        return PartyStore(url: directory.appendingPathComponent("party.json"))
    }

    func load() throws -> [String] {
        try loadMembers().map(\.name)
    }

    func loadMembers() throws -> [PartyMember] {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            // Older versions stored an array of names. Reading never rewrites it.
            if let names = try? decoder.decode([String].self, from: data) {
                return names.map { PartyMember(name: $0) }
            }
            let members = try decoder.decode([PartyMember].self, from: data)
            guard members.allSatisfy({ $0.bonus <= Int.max - 20 }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return members
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func save(_ names: [String]) throws {
        try saveMembers(names.map { PartyMember(name: $0) })
    }

    func saveMembers(_ members: [PartyMember]) throws {
        guard members.allSatisfy({ $0.bonus <= Int.max - 20 }) else {
            throw EncodingError.invalidValue(members, .init(codingPath: [], debugDescription: "Bonus exceeds d20 range."))
        }
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        let data: Data
        if members.allSatisfy({ $0.bonus == 0 }) {
            data = try encoder.encode(members.map(\.name))
        } else {
            data = try encoder.encode(members)
        }
        try data.write(to: url, options: .atomic)
    }
}
