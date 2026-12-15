import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

enum Kind: String, Codable, CaseIterable {
    case video, image, gif, web
    var title: String {
        switch self { case .video: return "视频"; case .image: return "静态图片"; case .gif: return "GIF"; case .web: return "网页" }
    }
    var icon: String {
        switch self { case .video: return "film"; case .image: return "photo"; case .gif: return "square.stack.3d.up"; case .web: return "globe" }
    }
}

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Wallpaper: Codable, Identifiable {
    var name: String
    var summary: String?
    var author: Author?
    var displayFit: Bool?
    var maxFPS: Int?
    var maxLines: Int?
    let type: Kind
    let file: String
    let width: Int
    let height: Int
    let fps: Double?
    let duration: Double?
    let created: Date
    var id: String = ""
    enum CodingKeys: String, CodingKey { case name, summary, author, displayFit, maxFPS, maxLines, type, file, width, height, fps, duration, created }
    var folder: URL { Library.root.appendingPathComponent(id, isDirectory: true) }
    var url: URL { folder.appendingPathComponent(file) }
    var dimensions: String { type == .web ? "自适应屏幕" : "\(width) × \(height)" }
    var detail: String {
        var parts = [type.title, dimensions]
        if let fps { parts.append("\(Int(fps.rounded())) fps") }
        if let duration { parts.append(String(format: "%02d:%02d", Int(duration.rounded())/60, Int(duration.rounded())%60)) }
        return parts.joined(separator: "  ·  ")
    }
    func write(to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: directory.appendingPathComponent("wallpaper.json"), options: .atomic)
    }
}

func thumbnail(_ source: CGImageSource, index: Int = 0, limit: Int) -> CGImage? {
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: limit,
        kCGImageSourceShouldCacheImmediately: true]
    return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
}

enum Library {
    static let identifier = "cn.yinhe.mac-wall-paper"
    static let card = CGSize(width: 304, height: 171)
    static let fm = FileManager.default
    #if WALLPAPER_TEST
    static let data = fm.temporaryDirectory.appendingPathComponent("wallpaper-tests-" + UUID().uuidString)
    #else
    static let data = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(identifier, isDirectory: true)
    #endif
    static let root = data.appendingPathComponent("Wallpapers", isDirectory: true)

    static func load() throws -> [Wallpaper] {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return folders.compactMap { folder -> Wallpaper? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("wallpaper.json")),
                  var wall = try? decoder.decode(Wallpaper.self, from: data),
                  Package.resource(wall.file, in: folder) != nil, wall.width > 0, wall.height > 0 else { return nil }
            wall.id = folder.lastPathComponent
            return fm.isReadableFile(atPath: wall.url.path) ? wall : nil
        }.sorted { $0.created > $1.created }
    }

    static func add(_ source: URL) async throws -> Wallpaper {
        let id = UUID().uuidString
        let temp = root.appendingPathComponent("." + id, isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) } }
        let (file, manifest) = try Package.prepare(source, at: temp)
        let fallback = source.hasDirectoryPath ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        let title = manifest.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = title.isEmpty ? fallback : title
        let url = temp.appendingPathComponent(file)
        let cover: CGImage
        var wall: Wallpaper
        if ["html", "htm"].contains(url.pathExtension.lowercased()) {
            cover = try await WebSurface.preview(root: temp, file: file)
            wall = Wallpaper(name: name, type: .web, file: file, width: cover.width, height: cover.height,
                             fps: nil, duration: nil, created: Date(), id: id)
        } else if let image = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
           var width = properties[kCGImagePropertyPixelWidth] as? Int,
           var height = properties[kCGImagePropertyPixelHeight] as? Int,
           let frame = thumbnail(image, limit: 960) {
            if (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 { swap(&width, &height) }
            let gif = (CGImageSourceGetType(image) as String?) == UTType.gif.identifier
            cover = frame
            wall = Wallpaper(name: name, type: gif ? .gif : .image, file: file, width: width, height: height,
                             fps: nil, duration: nil, created: Date(), id: id)
        } else {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            guard try await asset.load(.isPlayable), duration.isFinite, duration > 0,
                  let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem("无法解码这个文件。") }
            let (natural, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
            let size = natural.applying(transform)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.maximumSize = CGSize(width: 960, height: 960)
            generator.requestedTimeToleranceAfter = .zero
            generator.requestedTimeToleranceBefore = .zero
            generator.appliesPreferredTrackTransform = true
            cover = try await generator.image(at: .zero).image
            wall = Wallpaper(name: name, type: .video, file: file, width: Int(abs(size.width)), height: Int(abs(size.height)),
                             fps: Double(rate), duration: duration, created: Date(), id: id)
        }
        wall.author = manifest.author.flatMap { $0.isEmpty ? nil : $0 }
        wall.summary = manifest.summary
        wall.displayFit = manifest.displayFit
        if let fps = manifest.maxFPS, [0,15,24,30,48,60,90,120].contains(fps) { wall.maxFPS = fps }
        if let lines = manifest.maxLines, [0,480,720,1080,1440,2160].contains(lines) { wall.maxLines = lines }
        let scale = max(card.width / CGFloat(cover.width), card.height / CGFloat(cover.height))
        let w = CGFloat(cover.width) * scale, h = CGFloat(cover.height) * scale
        guard let context = CGContext(data: nil, width: Int(card.width), height: Int(card.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Problem("无法创建缩略图。") }
        context.interpolationQuality = .high
        context.draw(cover, in: CGRect(x: (card.width-w)/2, y: (card.height-h)/2, width: w, height: h))
        guard let result = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
        else { throw Problem("无法生成预览。") }
        try png.write(to: temp.appendingPathComponent("preview.png"))
        try wall.write(to: temp)
        try fm.moveItem(at: temp, to: wall.folder)
        return wall
    }
}
