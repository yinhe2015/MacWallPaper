#if WALLPAPER_TEST
import AppKit
import WebKit

@main struct DesktopTests {
    @MainActor static func main() {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                try await run()
                app.terminate(nil)
            } catch {
                print(error)
                exit(1)
            }
        }
        app.run()
    }

    @MainActor static func run() async throws {
        let fm = FileManager.default
        let engine = Playback()
        defer {
            engine.stop()
            try? fm.removeItem(at: Library.data)
        }
        let wall = Wallpaper(name: "Test", type: .web, file: "aurora.html", width: 912,
                             height: 513, fps: nil, duration: nil, created: Date(), id: "aurora")
        try fm.createDirectory(at: Library.root, withIntermediateDirectories: true)
        let source = URL(fileURLWithPath: "Examples/Aurora")
        try fm.copyItem(at: source, to: wall.folder)
        let image = try await WebSurface.preview(root: wall.folder, file: wall.file)
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try png.write(to: wall.folder.appendingPathComponent("preview.png"))
        for warm in [false, true] {
            if warm {
                WebSurface.warmUp()
                try await Task.sleep(nanoseconds: 6_000_000_000)
            }
            let start = Date()
            try await engine.show(wall, limits: Limits(fps: 30, lines: 0), keepPosition: false, fill: true)
            let window = engine.windows[0]
            let page = window.page!
            // Run in a small auxiliary window even when the desktop is on another Space.
            window.orderOut(nil)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.level = .floating
            window.setFrame(NSRect(x: 12, y: 80, width: 256, height: 144), display: true)
            window.orderFrontRegardless()
            let cover = page.subviews.compactMap { $0 as? NSImageView }.first!
            precondition(!cover.isHidden && cover.image != nil)
            print("warm",warm,"window",window.windowNumber,"preview",Date().timeIntervalSince(start))
            fflush(stdout)
            for _ in 0..<500 {
                if cover.isHidden { break }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            precondition(cover.isHidden)
            print("live",Date().timeIntervalSince(start))
            fflush(stdout)
            let result = try await page.web.evaluateJavaScript("window.token = 'alive'; document.images[0].naturalWidth")
            precondition((result as? Int ?? 0) > 0)
            for _ in 0..<100 {
                engine.layout()
                precondition(engine.windows[0] === window && window.page === page)
            }
            let value = try await page.web.evaluateJavaScript("window.token")
            precondition(value as? String == "alive")
            window.orderOut(nil)
            try await Task.sleep(nanoseconds: 300_000_000)
            precondition(!cover.isHidden && cover.image != nil)
            window.setFrame(NSRect(x: 12, y: 80, width: 256, height: 144), display: true)
            window.orderFrontRegardless()
            try await Task.sleep(nanoseconds: 600_000_000)
            precondition(cover.isHidden)
            engine.paused = true
            try await Task.sleep(nanoseconds: 700_000_000)
            precondition(!cover.isHidden)
            engine.paused = false
            try await Task.sleep(nanoseconds: 700_000_000)
            precondition(cover.isHidden && !page.web.isHidden)
            page.webViewWebContentProcessDidTerminate(page.web)
            precondition(!cover.isHidden && cover.image != nil)
            for _ in 0..<500 {
                if cover.isHidden { break }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            precondition(cover.isHidden)
            let loaded = try await page.web.evaluateJavaScript("typeof window.token === 'undefined' && document.images[0].naturalWidth > 0")
            precondition(loaded as? Bool == true)
            engine.stop()
        }
        print("Desktop reuse, cover, warm-up, pause, resume and reload passed")
    }
}
#endif
