import AppKit
import WebKit
import UniformTypeIdentifiers

// Serve only regular files under one wallpaper's directory. Never expose the
// user's home directory, a file:// origin or a native JavaScript bridge.
private final class LocalFiles: NSObject, WKURLSchemeHandler {
    var root: URL?
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let root, let url = task.request.url, url.host == "local",
              let file = Package.resource(String(url.path.dropFirst()), in: root) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        do {
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            let ext = file.pathExtension.lowercased()
            let mime = ["js":"text/javascript","mjs":"text/javascript","css":"text/css","html":"text/html",
                        "htm":"text/html","svg":"image/svg+xml","json":"application/json","wasm":"application/wasm"][ext]
                ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            let response = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count,
                                       textEncodingName: mime.hasPrefix("text/") ? "utf-8" : nil)
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

@MainActor final class WebSurface: NSView, WKNavigationDelegate {
    let web: WKWebView
    private let still = NSImageView()
    private let desktop: Bool
    private var fallback: NSImage?
    private var revision = 0
    private var paused = false
    private var ready = false
    private var error: Error?
    private static var rules: WKContentRuleList?

    private static func contentRules() async throws -> WKContentRuleList {
        if let rules { return rules }
        let rulesJSON = ["^https?:", "^wss?:", "^ftp:", "^file:"].map { pattern in
            ["trigger": ["url-filter": pattern], "action": ["type": "block"]]
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: rulesJSON), as: UTF8.self)
        let result = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "MacWallPaper-local-v1", encodedContentRuleList: json)
        guard let result else { throw Problem("无法初始化网页资源规则。") }
        rules = result
        return result
    }
    static func prepare() async throws { _ = try await contentRules() }

    // Warm a single blank, isolated web process while the user browses.
    // Each instance is bound to a single wallpaper and never reassigned.
    private static var spare: (WKWebView, LocalFiles)?
    static func warmUp() {
        guard spare == nil else { return }
        let pair = makeBrowser()
        spare = pair
        pair.0.evaluateJavaScript("0", completionHandler: nil)
    }
    static func discardSpare() { spare = nil }

    private static func makeBrowser() -> (WKWebView, LocalFiles) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .audio
        let files = LocalFiles()
        config.setURLSchemeHandler(files, forURLScheme: "wallpaper")
        return (WKWebView(frame: .zero, configuration: config), files)
    }

    init(frame: NSRect, root: URL, file: String, desktop: Bool = false) {
        self.desktop = desktop
        let (browser, files) = Self.spare ?? Self.makeBrowser()
        Self.spare = nil
        web = browser
        files.root = root
        if let rules = Self.rules { browser.configuration.userContentController.add(rules) }
        web.frame = NSRect(origin: .zero, size: frame.size)
        super.init(frame: frame)
        web.navigationDelegate = self
        web.autoresizingMask = [.width,.height]
        web.underPageBackgroundColor = .black
        addSubview(web)
        still.frame = bounds
        still.autoresizingMask = [.width,.height]
        still.imageScaling = .scaleAxesIndependently
        still.isHidden = true
        addSubview(still)
        if desktop {
            fallback = NSImage(contentsOf: root.appendingPathComponent("preview.png"))
            showFallback()
        }
        let entry = URL(string: "wallpaper://local/")!.appendingPathComponent(file)
        web.load(URLRequest(url: entry))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        let local = url?.scheme == "wallpaper" && url?.host == "local"
        decisionHandler(local && action.targetFrame != nil ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        error = nil
        if paused { freeze() }
        else if desktop { revealAfterPaint() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.error = error
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.error = error
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        revision += 1
        ready = false
        showFallback()
        webView.reload()
    }

    private func showFallback() {
        guard let fallback else { return }
        still.image = fallback
        still.isHidden = false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard desktop else { return }
        let center = NotificationCenter.default
        let event = NSWindow.didChangeOcclusionStateNotification
        center.removeObserver(self, name: event, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(visibilityChanged), name: event, object: window)
        }
    }

    @objc private func visibilityChanged() {
        guard ready, !paused else { return }
        revision += 1
        if window?.occlusionState.contains(.visible) == true {
            revealAfterPaint()
        } else {
            // WebKit can discard the backing surface while another Space is active.
            showFallback()
        }
    }

    private func revealAfterPaint() {
        guard window?.occlusionState.contains(.visible) == true else {
            showFallback()
            return
        }
        let current = revision
        // didFinish and even takeSnapshot can succeed before the compositor
        // has a frame. Wait in an isolated world for two visible paints.
        let script = "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done())))"
        web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { [weak self] _ in
            guard let self, self.ready, !self.paused, self.revision == current,
                  self.window?.occlusionState.contains(.visible) == true else { return }
            self.still.isHidden = true
            self.still.image = nil
            let config = WKSnapshotConfiguration()
            config.snapshotWidth = 960
            self.web.takeSnapshot(with: config) { [weak self] image, _ in
                guard let self, self.revision == current, let image else { return }
                self.fallback = image
            }
        }
    }

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        revision += 1
        paused = value
        web.setAllMediaPlaybackSuspended(value, completionHandler: nil)
        if value {
            if ready { freeze() }
        } else {
            web.isHidden = false
            if ready { revealAfterPaint() }
        }
    }
    private func freeze() {
        let current = revision
        web.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self, self.paused, self.revision == current, let image else { return }
            self.fallback = image
            self.still.image = image
            self.still.isHidden = false
            self.web.isHidden = true
        }
    }

    static func preview(root: URL, file: String) async throws -> CGImage {
        try await prepare()
        let rect = NSRect(x: 0, y: 0, width: 912, height: 513)
        let view = WebSurface(frame: rect, root: root, file: file)
        let host = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = view
        defer { view.web.stopLoading(); host.close() }
        for _ in 0..<160 {
            if let error = view.error { throw error }
            if view.ready { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard view.ready else { throw Problem("网页加载超时，请检查主文件。") }
        try await Task.sleep(nanoseconds: 300_000_000)
        let image = try await view.web.takeSnapshot(configuration: nil)
        guard let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw Problem("无法生成网页预览。")
        }
        return pixels
    }
}
