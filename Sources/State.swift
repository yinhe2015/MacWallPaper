import Foundation

struct Preferences: Codable, Equatable {
    var fps = 0
    var lines = 0
    var fit = false
    var window: String?
}

struct History: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        let id: String
        let usedAt: Date
    }
    var current: String?
    var entries: [Entry] = []

    // Opening the app or changing render limits must not bump the last selection time.
    mutating func select(_ id: String, at date: Date = Date()) {
        let alreadyCurrent = current == id && entries.first?.id == id
        let timestamp = alreadyCurrent ? (entries.first?.usedAt ?? date) : date
        current = id
        entries.removeAll { $0.id == id }
        entries.insert(Entry(id: id, usedAt: timestamp), at: 0)
    }

    mutating func reconcile(_ available: Set<String>) {
        var seen = Set<String>()
        entries.removeAll { !available.contains($0.id) || !seen.insert($0.id).inserted }
        if let id = current, available.contains(id) {
            if let index = entries.firstIndex(where: { $0.id == id }) {
                let item = entries.remove(at: index)
                entries.insert(item, at: 0)
            } else { select(id) }
        } else {
            current = entries.first?.id
        }
    }
}

struct StateFiles {
    let directory: URL
    private var setting: URL { directory.appendingPathComponent("setting.json") }
    private var history: URL { directory.appendingPathComponent("history.json") }
    private var legacy: URL { directory.appendingPathComponent("settings.json") }
    private struct OldSelection: Decodable { let current: String? }

    private func read<T: Decodable>(_ type: T.Type, _ url: URL) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(contentsOf: url))
    }
    private func write<T: Encodable>(_ value: T, _ url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .atomic)
    }
    func save(_ value: Preferences) throws { try write(value, setting) }
    func save(_ value: History) throws { try write(value, history) }

    func load(available: Set<String>) throws -> (Preferences, History) {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let migrating = fm.fileExists(atPath: legacy.path)
        let hasSetting = fm.fileExists(atPath: setting.path)
        let hasHistory = fm.fileExists(atPath: history.path)
        let prefs = hasSetting || migrating ? try read(Preferences.self, hasSetting ? setting : legacy) : Preferences()
        var recent = hasHistory ? try read(History.self, history) : History()
        if migrating && !hasHistory, let id = try read(OldSelection.self, legacy).current {
            recent.select(id)
        }
        let previous = recent
        recent.reconcile(available)
        if !hasSetting { try save(prefs) }
        if !hasHistory || previous != recent { try save(recent) }
        // A partially completed migration can safely resume at the next launch.
        if migrating { try fm.removeItem(at: legacy) }
        return (prefs, recent)
    }
}
