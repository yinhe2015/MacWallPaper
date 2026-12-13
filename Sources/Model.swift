import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

extension UTType {
    static let wpkg = UTType(exportedAs: "cn.yinhe.mac-wall-paper.wpkg", conformingTo: .zip)
}

enum Page: String {
    case home = "首页", library = "壁纸库", history = "历史壁纸", settings = "设置"
    var symbol: String {
        switch self { case .home: return "house"; case .library: return "square.grid.2x2"; case .history: return "clock.arrow.circlepath"; case .settings: return "gearshape" }
    }
}

@MainActor final class Model: ObservableObject {
    @Published var page = Page.home
    @Published var walls: [Wallpaper] = []
    @Published var selected: String = ""
    @Published var busy = false
    @Published var login = SMAppService.mainApp.status
    @Published var paused = false { didSet { engine.paused = paused; changed?() } }
    @Published private(set) var preferences = Preferences()
    @Published private(set) var history = History()
    private let files = StateFiles(directory: Library.data)
    private var writable = false
    var recentWalls: [(wall: Wallpaper, usedAt: Date)] {
        let byID = Dictionary(uniqueKeysWithValues: walls.map { ($0.id, $0) })
        return history.entries.compactMap { entry in
            byID[entry.id].map { (wall: $0, usedAt: entry.usedAt) }
        }
    }
    private func updateHistory(_ change: (inout History) -> Void) {
        guard writable else { return }
        var next = history
        change(&next)
        guard next != history else { return }
        do { try files.save(next); history = next }
        catch { alert(error.localizedDescription) }
    }
    var fps: Int {
        get { preferences.fps }
        set { update { $0.fps = newValue }; refresh() }
    }
    var lines: Int {
        get { preferences.lines }
        set { update { $0.lines = newValue }; refresh() }
    }
    var fit: Bool {
        get { preferences.fit }
        set { update { $0.fit = newValue }; engine.fill = !effectiveFit; if current?.type != .web { engine.layout() } }
    }
    func update(_ change: (inout Preferences) -> Void) {
        guard writable else { return }
        var next = preferences
        change(&next)
        guard preferences != next else { return }
        do { try files.save(next); preferences = next }
        catch { alert(error.localizedDescription) }
    }
    let engine = Playback()
    private var pending: Task<Void,Never>?
    var changed: (() -> Void)?
    var current: Wallpaper? { walls.first { $0.id == selected } }
    var limits: Limits { limits(for: current) }
    var effectiveFit: Bool { current?.displayFit ?? fit }
    func limits(for wall: Wallpaper?) -> Limits {
        Limits(fps: wall?.maxFPS ?? fps, lines: wall?.maxLines ?? lines)
    }
    var animated: Bool { current.map { $0.type != .image } ?? false }

    func start() {
        do {
            walls = try Library.load()
            (preferences, history) = try files.load(available: Set(walls.map(\.id)))
            writable = true
            let id = history.current
            if let wall = walls.first(where: { $0.id == id }) ?? walls.first { apply(wall) }
        } catch { alert(error.localizedDescription) }
    }

    var panelVisible = false { didSet { prepareNextWebPage() } }

    private func prepareNextWebPage() {
        // Keep at most one blank process. It has no access to wallpaper files
        // until selection. Release it during normal web wallpaper playback.
        if (panelVisible || current?.type != .web) && walls.contains(where: { $0.type == .web }) {
            WebSurface.warmUp()
        } else {
            WebSurface.discardSpare()
        }
    }

    // Keep startup errors available without interrupting a background launch.
    private(set) var deferredError: String?
    func presentDeferredError() {
        guard let message = deferredError else { return }
        deferredError = nil
        alert(message)
    }
    func alert(_ text: String) {
        guard panelVisible else { deferredError = text; changed?(); return }
        let alert = NSAlert()
        alert.messageText = "MacWallPaper"
        alert.informativeText = text
        alert.runModal()
    }
    func select(_ wall: Wallpaper) {
        // Reopening the current wallpaper should not seek or change its pause state.
        if selected == wall.id {
            if pendingSelection != selected { pending?.cancel() }
            return
        }
        apply(wall)
    }
    private var pendingSelection: String?
    func apply(_ wall: Wallpaper, preserve: Bool = false) {
        pending?.cancel()
        pendingSelection = wall.id
        pending = Task {
            do {
                try Task.checkCancellation()
                try await engine.show(wall, limits: limits(for: wall), keepPosition: preserve, fill: !(wall.displayFit ?? fit))
                selected = wall.id
                prepareNextWebPage()
                if !preserve { paused = false }
                updateHistory { $0.select(wall.id) }
                changed?()
            } catch {
                if !Task.isCancelled { alert(error.localizedDescription) }
            }
        }
    }
    func refresh() { if let current, current.type != .web { apply(current, preserve: true) } }

    func choose() {
        let picker = NSOpenPanel()
        picker.title = "导入壁纸"
        picker.prompt = "导入"
        picker.allowsMultipleSelection = true
        picker.allowedContentTypes = [.image, .movie, .gif, .html, .folder, .wpkg, .zip]
        picker.message = "可选择单个 HTML、多文件网页目录、WPKG / ZIP 壁纸包、图片或视频。"
        picker.canChooseDirectories = true
        if picker.runModal() == .OK { add(picker.urls) }
    }
    func add(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        busy = true
        page = .library
        Task {
            defer { busy = false }
            var errors: [String] = []
            var added: [Wallpaper] = []
            for url in urls {
                do {
                    let wall = try await Library.add(url)
                    added.append(wall)
                } catch { errors.append(url.lastPathComponent + "  " + error.localizedDescription) }
            }
            if let first = added.first {
                walls.insert(contentsOf: added, at: 0)
                apply(first)
            }
            if !errors.isEmpty { alert(errors.joined(separator: "\n")) }
        }
    }
    func export(_ wall: Wallpaper) {
        let panel = NSSavePanel()
        panel.title = "导出壁纸包"
        panel.allowedContentTypes = [.wpkg]
        panel.nameFieldStringValue = wall.name.replacingOccurrences(of: "/", with: "-") + ".wpkg"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority: .userInitiated) { try Package.export(wall, to: target) }.value
                NSWorkspace.shared.activateFileViewerSelecting([target])
            } catch { alert(error.localizedDescription) }
        }
    }

    func save(_ wall: Wallpaper, name: String, summary: String, author: Author? = nil) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = walls.firstIndex(where: { $0.id == wall.id }) else { throw Problem("请填写壁纸名称。") }
        var copy = walls[i]
        if let author { copy.author = author.isEmpty ? nil : author }
        copy.name = title
        copy.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        try copy.write(to: copy.folder)
        walls[i] = copy
        changed?()
    }
    func setOption<T>(_ wall: Wallpaper, _ key: WritableKeyPath<Wallpaper,T?>, _ value: T?) {
        guard let i = walls.firstIndex(where: { $0.id == wall.id }) else { return }
        var copy = walls[i]
        copy[keyPath: key] = value
        do {
            try copy.write(to: copy.folder)
            walls[i] = copy
            if selected == copy.id { refresh() }
        } catch { alert(error.localizedDescription) }
    }
    func remove(_ wall: Wallpaper) {
        let ask = NSAlert()
        ask.messageText = "将“\(wall.name)”移到废纸篓？"
        ask.informativeText = "只移除壁纸库中的副本，原始文件将保留。"
        ask.addButton(withTitle: "移到废纸篓")
        ask.addButton(withTitle: "取消")
        guard ask.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: wall.folder, resultingItemURL: nil)
            pending?.cancel()
            walls.removeAll { $0.id == wall.id }
            prepareNextWebPage()
            updateHistory { $0.reconcile(Set(walls.map(\.id))) }
            if selected == wall.id {
                engine.stop()
                selected = ""
                if let next = recentWalls.first?.wall ?? walls.first { apply(next) }
                changed?()
            }
        } catch { alert(error.localizedDescription) }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { alert(error.localizedDescription) }
        login = SMAppService.mainApp.status
    }
}
