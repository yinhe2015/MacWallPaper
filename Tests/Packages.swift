#if WALLPAPER_TEST
import AppKit
import WebKit

@main struct PackageTests {
    static let fm = FileManager.default
    static func put(_ text: String, _ file: URL) throws {
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
    static func reject(_ source: URL) async throws {
        do {
            _ = try await Library.add(source)
            throw Problem("未拒绝无效输入：\(source.lastPathComponent)")
        } catch let error as Problem {
            if error.message.hasPrefix("未拒绝") { throw error }
            print("Rejected:", error.message)
        }
    }
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let legacy = try JSONDecoder().decode(Author.self, from: Data(#"{"name":"A","websites":["example.org"]}"#.utf8))
        precondition(legacy.websites == ["https://example.org"] && legacy.wallpaperWebsites.isEmpty)
        let empty = try Author(name: "  ", websites: [" "], wallpaperWebsites: [""])
        precondition(empty.isEmpty)
        let onlyWallpaper = try Author(name: "", websites: [], wallpaperWebsites: ["demo.example", "demo.example", " "])
        let encoded = try JSONEncoder().encode(onlyWallpaper)
        let fields = try JSONSerialization.jsonObject(with: encoded) as! [String: [String]]
        precondition(fields == ["wallpaperWebsites": ["https://demo.example"]])
        let base = Library.data
        defer { try? fm.removeItem(at: base) }
        let dir = base.appendingPathComponent("demo", isDirectory: true)
        let assets = dir.appendingPathComponent("资源", isDirectory: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        let index = dir.appendingPathComponent("index.html")
        let single = "<body style='background:#dd0000'>Hello</body>"
        try put(single, index)
        let standalone = try await Library.add(index)
        precondition(standalone.type == .web && standalone.file == "index.html")
        let plain = try await Library.add(dir)
        precondition(plain.file == "index.html")
        try put(#"{"main":"wrong.html"}"#, dir.appendingPathComponent("index.json"))
        let ignored = try await Library.add(dir)
        precondition(ignored.file == "index.html")
        let package = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wpkg")
        defer { try? fm.removeItem(at: package) }
        let archive = Process()
        archive.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        archive.arguments = ["-c","-k","--norsrc",dir.path,package.path]
        try archive.run()
        archive.waitUntilExit()
        precondition(archive.terminationStatus == 0)
        try await reject(package)
        let manifest = dir.appendingPathComponent("wallpaper.json")
        try put(#"{"main":"../index.html"}"#, manifest)
        try await reject(dir)
        try put(#"{"main":"missing.html"}"#, manifest)
        try await reject(dir)
        try put("invalid",manifest)
        try await reject(dir)
        try put(#"{"name":"星空","type":"web","main":"资源/星 空.html","author":{"name":"Author","websites":["https://example.org","https://example.com"],"wallpaperWebsites":["https://example.org/demo","https://example.com/project"]}}"#, manifest)
        try put("<link rel='stylesheet' href='test.css'><body><script src='test.js'></script></body>", assets.appendingPathComponent("星 空.html"))
        try put("body.on{background:#00ff00}", assets.appendingPathComponent("test.css"))
        try put("document.body.className='on'", assets.appendingPathComponent("test.js"))
        let multi = try await Library.add(dir)
        precondition(multi.file == "资源/星 空.html" && multi.name == "星空" && multi.author?.websites.count == 2)
        precondition(multi.author?.wallpaperWebsites == ["https://example.org/demo", "https://example.com/project"])
        try fm.removeItem(at: dir)
        try Package.export(multi, to: package)
        let imported = try await Library.add(package)
        precondition(imported.file == multi.file && imported.author == multi.author && imported.id != multi.id)
        let list = try Library.load()
        precondition(list.count == 5 && list.contains { $0.id == imported.id })
        let image = NSBitmapImageRep(data: try Data(contentsOf: imported.folder.appendingPathComponent("preview.png")))!
        let pixel = image.colorAt(x: 150, y: 80)!
        print("Preview color",pixel)
        precondition(image.pixelsWide == 304 && image.pixelsHigh == 171 && pixel.greenComponent > 0.9 && pixel.redComponent < 0.1)
        let names = try fm.contentsOfDirectory(atPath: Library.root.path)
        precondition(!names.contains { $0.hasPrefix(".") })
        print("HTML, folder, manifest, nested CSS/JS, author, preview, WPKG round-trip and persistence passed")
    }
}
#endif
