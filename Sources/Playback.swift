import AppKit
import AVFoundation
import ImageIO

struct Limits {
    let fps: Int
    let lines: Int

    func size(_ wall: Wallpaper) -> CGSize {
        let w = CGFloat(wall.width), h = CGFloat(wall.height)
        if lines == 0 { return CGSize(width: w, height: h) }
        let scale = min(1, CGFloat(lines) / min(w,h), CGFloat(lines) * 16 / 9 / max(w,h))
        if scale >= 1 { return CGSize(width: w, height: h) }
        return CGSize(width: max(2, floor(w * scale / 2) * 2), height: max(2, floor(h * scale / 2) * 2))
    }

    // Request frames on a new time grid, preserving the source timeline and orientation.
    @MainActor func videoItem(_ wall: Wallpaper) async throws -> AVPlayerItem {
        let asset = AVURLAsset(url: wall.url)
        let item = AVPlayerItem(asset: asset)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem("无法读取视频轨道。") }
        let output = size(wall)
        let rate = wall.fps ?? 0
        let cap = fps > 0 && (rate == 0 || rate > Double(fps) + 0.001)
        if cap || Int(output.width) != wall.width || Int(output.height) != wall.height {
            let composition = AVMutableVideoComposition()
            composition.renderSize = output
            let (interval, transform, natural) = try await track.load(.minFrameDuration, .preferredTransform, .naturalSize)
            composition.frameDuration = cap ? CMTime(value: 1, timescale: CMTimeScale(fps)) :
                (interval.isNumeric && interval.seconds > 0 ? interval :
                    CMTime(seconds: 1 / max(1, wall.fps ?? 30), preferredTimescale: 60000))
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            let rect = CGRect(origin: .zero, size: natural).applying(transform)
            let adjusted = transform.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
                .concatenating(CGAffineTransform(scaleX: output.width / rect.width, y: output.height / rect.height))
            layer.setTransform(adjusted, at: .zero)
            instruction.layerInstructions = [layer]
            composition.instructions = [instruction]
            item.videoComposition = composition
        }
        return item
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class DesktopWindow: NSWindow {
    let displayID: CGDirectDisplayID
    let surface: CALayer
    private(set) var page: WebSurface?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(screen: NSScreen, player: AVPlayer?, fill: Bool, web: Wallpaper?) {
        displayID = screen.displayID
        if let player {
            let video = AVPlayerLayer(player: player)
            video.videoGravity = fill ? .resizeAspectFill : .resizeAspect
            surface = video
        } else {
            surface = CALayer()
            surface.contentsGravity = fill ? .resizeAspectFill : .resizeAspect
        }
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hasShadow = false
        backgroundColor = .black
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        canHide = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = surface
        view.wantsLayer = true
        if let web {
            page = WebSurface(frame: view.bounds, root: web.folder, file: web.file, desktop: true)
            contentView = page
        } else {
            contentView = view
        }
        setFrame(screen.frame, display: true)
    }
}

final class Frames {
    private let source: CGImageSource
    private let cache = NSCache<NSNumber, AnyObject>()
    private var endTimes: [Double] = []
    private let limit: Int
    let interval: Double
    init(_ wall: Wallpaper, limits: Limits) throws {
        guard let source = CGImageSourceCreateWithURL(wall.url as CFURL, nil) else { throw Problem("不能打开图片。") }
        self.source = source
        let size = limits.size(wall)
        limit = Int(max(size.width, size.height))
        cache.totalCostLimit = 96 * 1024 * 1024
        var shortest = 1.0
        if wall.type == .gif && CGImageSourceGetCount(source) > 1 {
            for i in 0..<CGImageSourceGetCount(source) {
                let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
                let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let seconds = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]) as? Double ?? 0.1
                let delay = seconds < 0.011 ? 0.1 : seconds
                endTimes.append((endTimes.last ?? 0) + delay)
                shortest = min(shortest, delay)
            }
        }
        interval = endTimes.isEmpty ? 0 : max(shortest, 1.0 / Double(limits.fps == 0 ? 120 : limits.fps))
    }
    func index(at time: Double) -> Int {
        guard let duration = endTimes.last else { return 0 }
        let t = time.truncatingRemainder(dividingBy: duration)
        return endTimes.firstIndex(where: { $0 > t }) ?? 0
    }
    func frame(_ index: Int) -> CGImage? {
        let key = NSNumber(value: index)
        if let hit = cache.object(forKey: key) { return (hit as! CGImage) }
        guard let image = thumbnail(source, index: index, limit: limit) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

@MainActor final class Playback {
    private var web: Wallpaper?
    private(set) var windows: [DesktopWindow] = []
    private(set) var player: AVQueuePlayer?
    private(set) var looper: AVPlayerLooper?
    private var frames: Frames?
    private var timer: Timer?
    private var still: CGImage?
    private var lastIndex = -1
    private var elapsed = 0.0
    private var started: Double?
    var paused = false { didSet { update() } }
    var sleeping = false { didSet { update() } }
    var fill = true
    private var loaded = false

    @MainActor func show(_ wall: Wallpaper, limits: Limits, keepPosition: Bool, fill: Bool) async throws {
        let position = keepPosition ? player?.currentTime() : nil
        let item = wall.type == .video ? try await limits.videoItem(wall) : nil
        if wall.type == .web { try await WebSurface.prepare() }
        let images = wall.type == .image || wall.type == .gif ? try Frames(wall, limits: limits) : nil
        let first = images?.frame(0)
        if images != nil && first == nil { throw Problem("图片解码失败。") }
        try Task.checkCancellation()
        stop()
        web = wall.type == .web ? wall : nil
        self.fill = fill
        if let item {
            let queue = AVQueuePlayer()
            queue.isMuted = true
            queue.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
            if let position, position.isNumeric { queue.currentItem?.seek(to: position, completionHandler: nil) }
        }
        frames = images
        still = first
        loaded = true
        layout()
    }

    func layout() {
        guard loaded else { return }
        // Display notifications also fire for changes that leave the desktop
        // geometry untouched. Never tear down a live page just to resize it.
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        var remaining = windows
        windows = screens.map { screen in
            if let index = remaining.firstIndex(where: { $0.displayID == screen.displayID }) {
                let window = remaining.remove(at: index)
                if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
                if let video = window.surface as? AVPlayerLayer {
                    video.videoGravity = fill ? .resizeAspectFill : .resizeAspect
                } else {
                    window.surface.contentsGravity = fill ? .resizeAspectFill : .resizeAspect
                }
                return window
            }
            let window = DesktopWindow(screen: screen, player: player, fill: fill, web: web)
            if let still { window.surface.contents = still }
            window.orderFrontRegardless()
            return window
        }
        for window in remaining { window.close() }
        update()
    }
    func stop() {
        loaded = false
        web = nil
        player?.pause()
        looper = nil
        player = nil
        timer?.invalidate()
        timer = nil
        frames = nil
        still = nil
        lastIndex = -1
        elapsed = 0
        started = nil
        for window in windows { window.close() }
        windows = []
    }
    private func update() {
        for window in windows { window.page?.setPaused(paused || sleeping) }
        if paused || sleeping || windows.isEmpty {
            player?.pause()
            if let started { elapsed += CACurrentMediaTime() - started }
            started = nil
            timer?.invalidate()
            timer = nil
        } else {
            player?.play()
            guard let frames, frames.interval > 0, timer == nil else { return }
            started = CACurrentMediaTime()
            let timer = Timer(timeInterval: frames.interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.drawFrame() } }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    private func drawFrame() {
        guard let frames, let started else { return }
        let index = frames.index(at: elapsed + CACurrentMediaTime() - started)
        guard index != lastIndex, let frame = frames.frame(index) else { return }
        lastIndex = index
        still = frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for window in windows { window.surface.contents = frame }
        CATransaction.commit()
    }
}
