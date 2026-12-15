#if WALLPAPER_TEST
import Foundation

@main struct UninstallTests {
    static func main() throws {
        let fm = FileManager.default
        let args = CommandLine.arguments
        let child = args.count == 2
        let token = child ? args[1] : UUID().uuidString
        precondition(UUID(uuidString: token) != nil)
        let id = "cn.yinhe.mac-wall-paper.test-\(token)"
        let root = fm.temporaryDirectory.appendingPathComponent(token)
        let app = root.appendingPathComponent("测试 ' $ App.app")
        let library = root.appendingPathComponent("Library")
        let data = library.appendingPathComponent("Application Support/\(id)")
        let original = root.appendingPathComponent("original")
        let helper = root.appendingPathComponent("helper-path")
        if child {
            let file = try Uninstaller.start(app: app, library: library, identifier: id) {}
            try file.path.write(to: helper, atomically: true, encoding: .utf8)
            Thread.sleep(forTimeInterval: 0.4)
            precondition(fm.fileExists(atPath: app.path) && fm.fileExists(atPath: file.path))
            try Data().write(to: data.appendingPathComponent("setting.json"))
            return
        }

        let contents = app.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let paths = ["Application Support/\(id)", "WebKit/\(id)", "Caches/\(id)", "HTTPStorages/\(id)",
                     "Saved Application State/\(id).savedState", "Preferences/\(id).plist"]
        for path in paths {
            try fm.createDirectory(at: library.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try Data().write(to: original)
        try fm.createSymbolicLink(at: data.appendingPathComponent("link"), withDestinationURL: original)
        let sibling = library.appendingPathComponent("WebKit/\(id).other")
        try Data().write(to: sibling)

        let parent = Process()
        parent.executableURL = URL(fileURLWithPath: args[0])
        parent.arguments = [token]
        try parent.run()
        parent.waitUntilExit()
        precondition(parent.terminationStatus == 0)
        let script = try String(contentsOf: helper, encoding: .utf8)
        for _ in 0..<100 where fm.fileExists(atPath: script) { Thread.sleep(forTimeInterval: 0.05) }
        precondition(!fm.fileExists(atPath: script) && !fm.fileExists(atPath: app.path))
        precondition(paths.allSatisfy { !fm.fileExists(atPath: library.appendingPathComponent($0).path) })
        precondition(fm.fileExists(atPath: original.path) && fm.fileExists(atPath: sibling.path))
        print("Parent exit, bundle, private data, helper cleanup and unrelated files OK")
    }
}
#endif
