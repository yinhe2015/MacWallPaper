import AppKit
import SwiftUI
import ServiceManagement

@main @MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let model = Model()
    private var panel: NSWindow?
    private var initialPackages: [URL] = []
    private var started = false
    private var status: NSStatusItem!
    private let menu = NSMenu()
    private let info = NSMenuItem()
    private let toggle = NSMenuItem(title: "暂停播放", action: #selector(pause), keyEquivalent: "p")

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let main = NSMenu()
        let edit = NSMenu(title: "编辑")
        main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        for (name, action, key) in [("剪切","cut:","x"), ("复制","copy:","c"), ("粘贴","paste:","v"), ("全选","selectAll:","a")] {
            edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "photo", accessibilityDescription: "MacWallPaper")
        status.button?.toolTip = "MacWallPaper · 点击显示菜单"
        status.menu = menu
        menu.delegate = self
        let control = menu.addItem(withTitle: "控制面板", action: #selector(openPanel), keyEquivalent: "")
        control.target = self
        menu.addItem(.separator())
        menu.addItem(info)
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 MacWallPaper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        model.changed = { [weak self] in self?.update() }
        update()
        let events = NSWorkspace.shared.notificationCenter
        events.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        events.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        model.start()
        started = true
        if !initialPackages.isEmpty {
            model.add(initialPackages)
            initialPackages = []
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        let packages = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "wpkg" }
        guard !packages.isEmpty else { return }
        if started { model.add(packages) } else { initialPackages += packages }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) {
        model.login = SMAppService.mainApp.status
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        return false
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { model.engine.layout() }
    func menuWillOpen(_ menu: NSMenu) { update() }
    private func update() {
        info.title = model.current?.name ?? "未选择壁纸"
        if let error = model.engine.looper?.error ?? model.engine.player?.currentItem?.error { info.title = error.localizedDescription }
        if let error = model.deferredError { info.title = error }
        toggle.isHidden = !model.animated
        toggle.title = model.paused ? "继续播放" : "暂停播放"
    }
    @objc func pause() { model.paused.toggle() }
    @objc func sleep() { model.engine.sleeping = true }
    @objc func wake() { model.engine.sleeping = false }

    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }
    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowWillClose(_ notification: Notification) { model.panelVisible = false; saveFrame() }
    func applicationWillTerminate(_ notification: Notification) { saveFrame() }
    private func saveFrame() {
        if let panel { model.update { $0.window = panel.frameDescriptor } }
    }

    @objc func openPanel() {
        if panel == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 902, height: 610),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "MacWallPaper 控制面板"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.isMovableByWindowBackground = true
            window.contentView = NSHostingView(rootView: Panel(model: model))
            window.setContentSize(NSSize(width: 902, height: 610))
            window.minSize = NSSize(width: 870, height: 530)
            window.center()
            if let saved = model.preferences.window { window.setFrame(from: saved) }
            window.delegate = self
            panel = window
        }
        NSApp.activate(ignoringOtherApps: true)
        model.panelVisible = true
        panel?.deminiaturize(nil)
        panel?.makeKeyAndOrderFront(nil)
        model.presentDeferredError()
    }
}
