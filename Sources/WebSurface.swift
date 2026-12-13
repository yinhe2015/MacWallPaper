import AppKit
import WebKit
import UniformTypeIdentifiers

// Serve only regular files under one wallpaper's directory. Never expose the
// user's home directory, a file:// origin or a native JavaScript bridge.
private final class LocalFiles: NSObject, WKURLSchemeHandler {
    let root: URL
    init(_ root: URL) { self.root = root }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "local",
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

    init(frame: NSRect, root: URL, file: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .audio
        config.setURLSchemeHandler(LocalFiles(root), forURLScheme: "wallpaper")
        if let rules = Self.rules { config.userContentController.add(rules) }
        web = WKWebView(frame: NSRect(origin: .zero, size: frame.size), configuration: config)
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
        if paused { freeze() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.error = error
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.error = error
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        web.setAllMediaPlaybackSuspended(value, completionHandler: nil)
        if value {
            if ready { freeze() }
        } else {
            web.isHidden = false
            still.isHidden = true
            still.image = nil
        }
    }
    private func freeze() {
        web.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self, self.paused, let image else { return }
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
