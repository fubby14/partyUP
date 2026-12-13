import Foundation

struct BestiaryError: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

// Personal files are independent. A single malformed entry must never prevent
// the GM from opening the party, the bundled cards, or other valid entries.
struct BestiaryStore {
    let directory: URL
    static let maxBytes = MonsterMarkdown.maxBytes

    // Keep the original path and bytes, including formatting that the Markdown
    // parser normalizes. Neither can be reconstructed reliably from the ID.
    struct Snapshot {
        let file: URL
        let data: Data
        let monster: Monster
    }

    struct Contents {
        var byID: [String: Snapshot] = [:]
        var entries: [Monster] { byID.values.map(\.monster) }
        var conflicts: [Monster] = []
        var warnings: [String] = []

        func checkEdit(_ replacement: Monster, replacing original: Monster) throws {
            guard original.isPersonal, replacement.isPersonal else {
                throw BestiaryError("Only personal monsters can be edited. Copy an SRD card first.")
            }
            guard replacement.id == original.id else {
                throw BestiaryError("Keep the original ID when editing a monster.")
            }
            guard byID[original.id]?.monster == original else { throw BestiaryStore.stale }
            let key = replacement.catalogNameKey
            if byID.values.contains(where: { $0.monster.id != original.id && $0.monster.catalogNameKey == key }) {
                throw BestiaryError("Another personal monster already has this name.")
            }
            // A valid duplicate can sort after the original and be hidden by
            // the normal load policy. It must still block an ambiguous edit.
            if conflicts.contains(where: {
                $0.id == original.id || $0.catalogNameKey == original.catalogNameKey || $0.catalogNameKey == key
            }) {
                throw BestiaryError("Another Markdown file conflicts with this monster. Resolve the duplicate and reopen Party Up.")
            }
        }
    }

    private static let stale = BestiaryError(
        "This monster changed, moved or was removed. Reopen Party Up to load the latest files before editing."
    )

    static func readMonster(at file: URL) throws -> Monster {
        try snapshot(at: file).monster
    }

    private static func snapshot(at file: URL) throws -> Snapshot {
        let data = try readData(at: file)
        guard let source = String(data: data, encoding: .utf8) else {
            throw BestiaryError("Use plain UTF-8 Markdown, at most 256 KB.")
        }
        return Snapshot(file: file, data: data, monster: try MonsterMarkdown.parse(source))
    }

    private static func readData(at file: URL) throws -> Data {
        let metadata = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              ["md", "markdown"].contains(file.pathExtension.lowercased()) else {
            throw BestiaryError("Choose an individual .md or .markdown file.")
        }
        guard (metadata.fileSize ?? 0) <= maxBytes else {
            throw BestiaryError("The Markdown file must be 256 KB or smaller.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else {
            throw BestiaryError("Use plain UTF-8 Markdown, at most 256 KB.")
        }
        return data
    }

    static func checkCollision(_ monster: Monster, against pool: [Monster]) throws {
        if let match = pool.first(where: { $0.sourceID == monster.id }) {
            throw BestiaryError("“\(match.name)” already uses this ID. Set a new ID under Advanced and use a unique name.")
        }
        let key = monster.catalogNameKey
        if pool.contains(where: { $0.catalogNameKey == key }) {
            throw BestiaryError("A creature named “\(monster.name)” already exists. Give this one a different name.")
        }
    }

    func read() throws -> Contents {
        var result = Contents()
        var names = Set<String>()
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles])
        } catch CocoaError.fileReadNoSuchFile { return result }
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where ["md", "markdown"].contains(url.pathExtension.lowercased()) {
            do {
                let snapshot = try Self.snapshot(at: url)
                let monster = snapshot.monster
                // Existing files compete only with other personal files. Library
                // handles SRD overlap at load time and rejects it on explicit Add.
                let key = monster.catalogNameKey
                if result.byID[monster.id] != nil || names.contains(key) {
                    result.conflicts.append(monster)
                    throw BestiaryError("Another personal card already uses this ID or name.")
                }
                names.insert(key)
                result.byID[monster.id] = snapshot
            } catch {
                result.warnings.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        return result
    }

    static func document(for monster: Monster) throws -> Data {
        guard monster.isPersonal else { throw BestiaryError("Only personal monsters can be saved here.") }
        let text = try MonsterMarkdown.encode(monster)
        guard text.utf8.count <= maxBytes else { throw BestiaryError("Keep the card under 256 KB.") }
        guard try MonsterMarkdown.parse(text) == monster else {
            throw BestiaryError("The Markdown couldn’t preserve all fields. Check headings, tags and descriptions.")
        }
        return Data(text.utf8)
    }

    @discardableResult
    func insert(_ monster: Monster) throws -> Snapshot {
        let data = try Self.document(for: monster)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        // IDs contain only validated lowercase kebab segments. Their namespace
        // separators are never interpreted as directories.
        let stem = monster.id.replacingOccurrences(of: "/", with: "__")
        let destination = directory.appendingPathComponent(stem + ".md")
        let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: temporary) }
        do {
            try fm.moveItem(at: temporary, to: destination)
        } catch CocoaError.fileWriteFileExists {
            throw BestiaryError("A file with this ID already exists. Use a new ID to keep both files.")
        }
        return Snapshot(file: destination, data: data, monster: monster)
    }

    func replace(_ replacement: Monster, replacing expected: Snapshot) throws -> Contents {
        let data = replacement == expected.monster ? nil : try Self.document(for: replacement)
        var result: Result<Contents, Error>?
        var coordinationError: NSError?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: expected.file, options: .forReplacing, error: &coordinationError) { url in
            result = Result {
                var current = try read()
                guard let actual = current.byID[expected.monster.id],
                      actual.file.standardizedFileURL.path == expected.file.standardizedFileURL.path,
                      actual.data == expected.data,
                      url.resolvingSymlinksInPath().path == actual.file.resolvingSymlinksInPath().path else {
                    throw Self.stale
                }
                try current.checkEdit(replacement, replacing: expected.monster)
                guard let data else { return current }
                // Check again immediately before the atomic write, including
                // edits made by a text editor that ignores file coordination.
                guard try Self.readData(at: url) == expected.data else { throw Self.stale }
                try data.write(to: url, options: .atomic)
                current.byID[replacement.id] = Snapshot(file: actual.file, data: data, monster: replacement)
                return current
            }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw Self.stale
    }
}
