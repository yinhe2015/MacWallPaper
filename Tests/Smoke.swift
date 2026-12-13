import AppKit
import AVFoundation
import ImageIO

@main struct Smoke {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let limits = Limits(fps: 15, lines: 720)
        let model = Model()
        for path in CommandLine.arguments.dropFirst() {
            let wall = try await Library.add(URL(fileURLWithPath: path))
            defer { try? FileManager.default.removeItem(at: wall.folder) }
            let cover = NSBitmapImageRep(data: try Data(contentsOf: wall.folder.appendingPathComponent("preview.png")))!
            precondition(cover.pixelsWide == 304 && cover.pixelsHigh == 171)
            model.walls = [wall]
            model.setOption(wall, \.maxFPS, 24)
            model.setOption(wall, \.maxLines, 720)
            model.setOption(wall, \.displayFit, true)
            try model.save(wall, name: "测试名称", summary: "测试简介")
            let walls = try Library.load()
            let back = walls.first { $0.id == wall.id }!
            precondition(back.name == "测试名称" && back.summary == "测试简介")
            precondition(back.maxFPS == 24 && back.maxLines == 720 && back.displayFit == true)
            precondition(model.limits(for: back).fps == 24)
            model.setOption(back, \.maxFPS, nil)
            precondition(model.limits(for: model.walls.first).fps == model.fps)
            print(path, back.detail, "preview and edit OK")
            switch wall.type {
            case .web:
                precondition(["html", "htm"].contains(wall.url.pathExtension.lowercased()))
            case .gif:
                let frames = try Frames(wall, limits: limits)
                precondition(frames.index(at: 0.2) != 0 && frames.index(at: 1.01) == 0)
                precondition(frames.frame(2) != nil)
                print("GIF timing and loop OK")
            case .image:
                let image = try Frames(wall, limits: limits)
                precondition(image.interval == 0 && image.frame(0) != nil)
                print("static OK")
            case .video:
                let item = try await limits.videoItem(wall)
                let video = item.videoComposition!
                precondition(video.renderSize == CGSize(width: 1280, height: 720))
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                let queue = AVQueuePlayer()
                let loop = AVPlayerLooper(player: queue, templateItem: item)
                queue.currentItem!.add(output)
                queue.play()
                var times = [Double]()
                for _ in 0..<150 {
                    try await Task.sleep(nanoseconds: 10000000)
                    var actual = CMTime.zero
                    let time = queue.currentTime()
                    if output.hasNewPixelBuffer(forItemTime: time),
                       let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: &actual) {
                        precondition(CVPixelBufferGetWidth(buffer) == 1280 && CVPixelBufferGetHeight(buffer) == 720)
                        times.append(actual.seconds)
                    }
                }
                print("video",loop.status.rawValue, times.count, "frames",times.prefix(4))
                precondition(times.count >= 10 && times.count < 40)
                queue.pause()
            }
        }
    }
}
