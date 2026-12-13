import Foundation

@main struct HistoryTests {
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let store = StateFiles(directory: dir)
        let old = dir.appendingPathComponent("settings.json")
        let legacy = #"{"current":"b","fps":60,"lines":1080,"fit":true,"visited":true}"#
        try Data(legacy.utf8).write(to: old)
        let (prefs, migrated) = try store.load(available: ["a","b"])
        precondition(prefs.fps == 60 && prefs.lines == 1080 && prefs.fit)
        precondition(!fm.fileExists(atPath: old.path) && migrated.current == "b")
        let settings = try String(contentsOf: dir.appendingPathComponent("setting.json"), encoding: .utf8)
        precondition(!settings.contains("current"))
        var history = migrated
        history.select("a", at: Date(timeIntervalSince1970: 100))
        history.select("a", at: Date(timeIntervalSince1970: 200))
        precondition(history.entries.first!.usedAt.timeIntervalSince1970 == 100)
        history.select("b", at: Date(timeIntervalSince1970: 300))
        history.entries.append(history.entries[0])
        history.select("b")
        precondition(history.entries.map(\.id) == ["b","a"])
        precondition(history.entries.first?.usedAt.timeIntervalSince1970 == 300)
        for i in 0..<20 {
            let id = i.isMultiple(of: 2) ? "a" : "b"
            history.select(id, at: Date(timeIntervalSince1970: Double(400+i)))
            precondition(history.entries.count == 2 && history.entries.first?.id == id)
            precondition(Set(history.entries.map(\.id)).count == 2)
        }
        try store.save(history)
        let (_, loaded) = try store.load(available: ["a","b"])
        precondition(loaded == history && loaded.entries.map(\.id) == ["b","a"])
        let (_, fallback) = try store.load(available: ["a"])
        precondition(fallback.current == "a" && fallback.entries.count == 1)
        let (_, empty) = try store.load(available: [])
        precondition(empty.current == nil && empty.entries.isEmpty)
        print("Migration, settings separation, history order, deduplication, restoration and deleted files OK")
    }
}
