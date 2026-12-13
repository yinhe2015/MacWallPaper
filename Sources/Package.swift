import Foundation
import CArchive

struct Author: Codable, Equatable {
    var name: String
    var websites: [String]

    var wallpaperWebsites: [String]
    var isEmpty: Bool { name.isEmpty && websites.isEmpty && wallpaperWebsites.isEmpty }

    init(name: String, websites: [String], wallpaperWebsites: [String] = []) throws {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.websites = try Self.normalize(websites, label: "个人网站")
        self.wallpaperWebsites = try Self.normalize(wallpaperWebsites, label: "壁纸网站")
    }

    private static func normalize(_ sites: [String], label: String) throws -> [String] {
        var result = [String]()
        for site in sites {
            let address = site.trimmingCharacters(in: .whitespacesAndNewlines)
            if address.isEmpty { continue }
            let value = address.contains("://") ? address : "https://" + address
            guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased()),
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else {
                throw Problem("\(label)地址无效：\(address)")
            }
            if !result.contains(value) { result.append(value) }
        }
        return result
    }
    enum CodingKeys: String, CodingKey { case name, websites, website, wallpaperWebsites }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func sites(_ key: CodingKeys) throws -> [String] {
            if let single = try? c.decode(String.self, forKey: key) { return [single] }
            return try c.decodeIfPresent([String].self, forKey: key) ?? []
        }
        try self.init(name: c.decodeIfPresent(String.self, forKey: .name) ?? "",
                      websites: sites(c.contains(.websites) ? .websites : .website),
                      wallpaperWebsites: sites(.wallpaperWebsites))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !name.isEmpty { try c.encode(name, forKey: .name) }
        if !websites.isEmpty { try c.encode(websites, forKey: .websites) }
        if !wallpaperWebsites.isEmpty { try c.encode(wallpaperWebsites, forKey: .wallpaperWebsites) }
    }
}

struct Manifest: Decodable {
    var name: String?
    var summary: String?
    var author: Author?
    var type: String?
    var file: String?
    var main: String?
    var entry: String?
    var displayFit: Bool?
    var maxFPS: Int?
    var maxLines: Int?
    var path: String? { main ?? file ?? entry }

    static func read(_ path: URL) throws -> Manifest? {
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        guard try path.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 1024 * 1024 else {
            throw Problem("\(path.lastPathComponent) 过大。")
        }
        do { return try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: path)) }
        catch let error as Problem { throw error }
        catch { throw Problem("\(path.lastPathComponent) 的 JSON 格式或字段类型有误。") }
    }
}

enum Package {
    private static let fm = FileManager.default
    private static let maxBytes: Int64 = 8 * 1024 * 1024 * 1024
    private static let maxItems = 20000
    static let defaults = ["index.html", "wallpaper.mp4", "wallpaper.png", "wallpaper.jpg", "wallpaper.gif", "wallpaper.jpeg", "index.htm"]

    static func safePath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.isEmpty && !path.contains("\\") && !path.contains(":") && !path.contains("\0")
            && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
    static func resource(_ path: String, in root: URL) -> URL? {
        guard safePath(path) else { return nil }
        let url = root.appendingPathComponent(path)
        guard url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return url
    }

    // Never let an archive choose an absolute output path, link or file mode.
    private static func unpack(_ archive: URL, into root: URL) throws {
        let invalid = Problem("无法读取 ZIP 壁纸包，文件可能已损坏或加密。")
        guard let reader = archive_read_new() else { throw invalid }
        defer { archive_read_free(reader) }
        guard archive_read_support_format_zip(reader) == 0,
              archive_read_open_filename(reader, archive.path, 65536) == 0 else { throw invalid }
        var entry: OpaquePointer?
        var count = 0
        var total: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 131072)
        while true {
            let result = archive_read_next_header(reader, &entry)
            if result == 1 { break }
            guard result == 0, let item = entry, archive_entry_is_encrypted(item) == 0,
                  let bytes = archive_entry_pathname_utf8(item) ?? archive_entry_pathname(item),
                  var path = String(validatingUTF8: bytes) else { throw invalid }
            count += 1
            guard count <= maxItems else { throw Problem("壁纸包文件数量超过限制。") }
            let directory = archive_entry_filetype(item) == S_IFDIR
            while path.hasPrefix("./") { path.removeFirst(2) }
            if directory && path.hasSuffix("/") { path.removeLast() }
            if directory && path.isEmpty { continue }
            guard safePath(path), archive_entry_hardlink(item) == nil, archive_entry_symlink(item) == nil,
                  directory || archive_entry_filetype(item) == S_IFREG else {
                throw Problem("壁纸包包含不允许的路径或链接。")
            }
            if path == "__MACOSX" || path.hasPrefix("__MACOSX/") || path == ".DS_Store" { continue }
            let dest = root.appendingPathComponent(path)
            try fm.createDirectory(at: directory ? dest : dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if directory { continue }
            guard archive_entry_size(item) <= maxBytes - total else { throw Problem("壁纸包解压后超过 8 GB。") }
            guard !fm.fileExists(atPath: dest.path), fm.createFile(atPath: dest.path, contents: nil) else {
                throw Problem("壁纸包内有重复文件或目录冲突：\(path)")
            }
            let output = try FileHandle(forWritingTo: dest)
            defer { try? output.close() }
            while true {
                let size = buffer.withUnsafeMutableBytes { archive_read_data(reader, $0.baseAddress, $0.count) }
                guard size >= 0 else { throw invalid }
                if size == 0 { break }
                total += Int64(size)
                guard total <= maxBytes else { throw Problem("壁纸包解压后超过 8 GB。") }
                try output.write(contentsOf: Data(buffer.prefix(size)))
            }
        }
    }

    private static func copyFolder(_ source: URL, into root: URL) throws {
        let source = source.resolvingSymlinksInPath()
        let sourcePath = source.path + "/"
        guard !root.resolvingSymlinksInPath().path.hasPrefix(sourcePath) else {
            throw Problem("请选择单个壁纸的资源目录。")
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
        var failure: Error?
        guard let files = fm.enumerator(at: source, includingPropertiesForKeys: Array(keys), errorHandler: { _,error in
            failure = error
            return false
        }) else { throw Problem("无法读取文件夹。") }
        for case let file as URL in files {
            if [".DS_Store",".git","__MACOSX"].contains(file.lastPathComponent) { files.skipDescendants(); continue }
            let values = try file.resourceValues(forKeys: keys)
            guard values.isSymbolicLink != true, values.isDirectory == true || values.isRegularFile == true else {
                throw Problem("壁纸文件夹不能包含符号链接或特殊文件。")
            }
            let path = file.pathComponents.suffix(files.level).joined(separator: "/")
            guard safePath(path) else { throw Problem("资源路径无效。") }
            let dest = root.appendingPathComponent(path)
            if values.isDirectory == true { try fm.createDirectory(at: dest, withIntermediateDirectories: true) }
            else { try fm.copyItem(at: file, to: dest) }
        }
        if let failure { throw failure }
    }

    static func prepare(_ source: URL, at temp: URL) throws -> (String, Manifest) {
        let info = try source.resourceValues(forKeys: [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey])
        let ext = source.pathExtension.lowercased()
        let packed = ext == "wpkg" || ext == "zip"
        guard source.isFileURL, info.isSymbolicLink != true else { throw Problem("请选择本地文件。") }
        if info.isDirectory == true {
            guard resource("wallpaper.json", in: source) != nil
                    || defaults.contains(where: { resource($0, in: source) != nil }) else {
                throw Problem("文件夹缺少 index.html 或默认壁纸，请用 wallpaper.json 的 main 指定主文件。")
            }
            try copyFolder(source, into: temp)
        } else if info.isRegularFile == true && packed {
            try unpack(source, into: temp)
            let items = try fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
            if items.count == 1, let folder = items.first,
               resource("wallpaper.json", in: folder) != nil {
                for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                    try fm.moveItem(at: file, to: temp.appendingPathComponent(file.lastPathComponent))
                }
                try fm.removeItem(at: folder)
            }
        } else if info.isRegularFile == true {
            let file = ["html","htm"].contains(ext) ? "index.html" : "wallpaper." + ext
            try fm.copyItem(at: source, to: temp.appendingPathComponent(file))
            return (file, Manifest())
        } else { throw Problem("不支持这种文件。") }

        let metadata = try Manifest.read(temp.appendingPathComponent("wallpaper.json"))
        if packed && metadata == nil { throw Problem("WPKG / ZIP 包内必须包含 wallpaper.json。") }
        let explicit = metadata?.path
        guard let file = explicit ?? defaults.first(where: { resource($0, in: temp) != nil }),
              resource(file, in: temp) != nil else {
            throw Problem("找不到壁纸主文件：\(explicit ?? "请用 wallpaper.json 的 main 指定入口")。")
        }
        guard !["wallpaper.json","preview.png"].contains(file.lowercased()) else {
            throw Problem("主文件名与壁纸管理文件冲突。")
        }
        return (file, metadata ?? Manifest())
    }

    static func export(_ wall: Wallpaper, to target: URL) throws {
        guard !target.resolvingSymlinksInPath().path.hasPrefix(Library.data.resolvingSymlinksInPath().path + "/")
        else { throw Problem("请将壁纸包保存到壁纸库之外。") }
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wpkg")
        defer { try? fm.removeItem(at: temp) }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = ["-c","-k","--norsrc","--noextattr","--noqtn",wall.folder.path,temp.path]
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Problem("无法生成 WPKG 文件。") }
        if fm.fileExists(atPath: target.path) { _ = try fm.replaceItemAt(target, withItemAt: temp) }
        else { try fm.moveItem(at: temp, to: target) }
    }
}
