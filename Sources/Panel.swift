import SwiftUI
import AVFoundation
import ImageIO

private func fullPreview(_ wall: Wallpaper) async -> CGImage? {
    if wall.type == .web { return nil }
    if wall.type == .video {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: wall.url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1440, height: 1440)
        generator.requestedTimeToleranceAfter = .zero
        return try? await generator.image(at: .zero).image
    }
    guard let source = CGImageSourceCreateWithURL(wall.url as CFURL, nil) else { return nil }
    return thumbnail(source, limit: 1440)
}
import ServiceManagement

private let accent = Color(red: 0.37, green: 0.34, blue: 0.90)
private let previews = NSCache<NSString, NSImage>()

struct Cover: View {
    let wall: Wallpaper
    var large = false
    @State private var high: NSImage?
    var body: some View {
        Color.black.aspectRatio(16/9, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    Image(nsImage: high ?? image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
            }
            .task(id: wall.id) {
                high = nil
                guard large else { return }
                let frame = await fullPreview(wall)
                if !Task.isCancelled, let frame { high = NSImage(cgImage: frame, size: .zero) }
            }
    }
    var image: NSImage {
        if let cached = previews.object(forKey: wall.id as NSString) { return cached }
        let cover = NSImage(contentsOf: wall.folder.appendingPathComponent("preview.png")) ?? NSImage()
        previews.countLimit = 24
        previews.setObject(cover, forKey: wall.id as NSString)
        return cover
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @State private var filter: Kind?
    @State private var inspected: String?
    @State private var dropping = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                    Text("MacWallPaper").font(.system(size: 15, weight: .bold, design: .rounded))
                }.padding(.bottom, 24).padding(.top, 44)
                nav(.home)
                nav(.library)
                nav(.history)
                Spacer()
                Divider().padding(.vertical, 6)
                nav(.settings)
            }
            .padding(.horizontal, 14).padding(.bottom, 18)
            .frame(width: 190).background(.ultraThinMaterial)
            Divider()
            VStack(spacing: 0) {
                HStack {
                    Text(model.page.rawValue).font(.system(size: 25, weight: .bold))
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                    if model.page == .library {
                        Button { filter = nil; model.choose() } label: {
                            Label("导入壁纸", systemImage: "plus").padding(.horizontal, 6)
                        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy)
                    }
                }.padding(.horizontal, 30).padding(.top, 38).padding(.bottom, 22)
                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            switch model.page {
                            case .home: home
                            case .library: library
                            case .history: history
                            case .settings: settings
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 30).padding(.bottom, 26)
                    }.onChange(of: model.history.current) { _ in
                        if model.page == .history { proxy.scrollTo("history-top", anchor: .top) }
                    }
                }
            }.background(Color(nsColor: .windowBackgroundColor))
            if model.page == .library || model.page == .history, let wall = model.walls.first(where: { $0.id == inspected }) {
                Divider()
                WallpaperInspector(model: model, wall: wall, name: wall.name, summary: wall.summary ?? "") {
                    inspected = nil
                }.id(wall.id)
            }
        }.ignoresSafeArea().tint(accent)
            .frame(minWidth: 870, minHeight: 530)
            .overlay { if dropping { RoundedRectangle(cornerRadius: 18).stroke(accent, lineWidth: 5).allowsHitTesting(false) } }
            .onChange(of: filter) { _ in inspected = nil }
            .onChange(of: model.page) { _ in inspected = nil }
            .onChange(of: model.walls.map(\.id)) { ids in
                if let inspected, !ids.contains(inspected) { self.inspected = nil }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard !model.busy else { return false }
                filter = nil
                model.add(urls)
                return true
            } isTargeted: { dropping = $0 }
    }

    func nav(_ page: Page) -> some View {
        let active = model.page == page
        return Button { model.page = page } label: {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).symbolVariant(active ? .fill : .none).frame(width: 20)
                Text(page.rawValue).fontWeight(active ? .semibold : .regular)
                Spacer()
                if page == .library { Text("\(model.walls.count)").font(.callout).foregroundStyle(.secondary) }
            }.font(.system(size: 15)).padding(.horizontal, 12).frame(height: 38)
                .foregroundStyle(active ? (scheme == .dark ? Color(red: 0.70, green: 0.67, blue: 1) : accent) : Color.primary)
                .background(active ? accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(page.rawValue)
    }

    @ViewBuilder var home: some View {
        if let wall = model.current {
            VStack(alignment: .leading, spacing: 20) {
                Cover(wall: wall, large: true)
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 132)
                    }
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 7) {
                            Circle().fill(model.animated && model.paused ? Color.orange : .mint).frame(width: 7, height: 7)
                            Text(model.animated ? (model.paused ? "已暂停" : "正在播放") : "使用中").font(.callout)
                        }.padding(.vertical, 6).padding(.horizontal, 11).background(.black.opacity(0.38), in: Capsule()).padding(18)
                    }
                    .overlay(alignment: .bottomLeading) {
                        HStack {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(wall.name).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                                Text(wall.detail).foregroundStyle(.white.opacity(0.84))
                            }
                            Spacer()
                            if model.animated {
                                Button { model.paused.toggle() } label: {
                                    Label(model.paused ? "继续播放" : "暂停播放",
                                          systemImage: model.paused ? "play.fill" : "pause.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .fixedSize().padding(.horizontal, 16).frame(height: 40)
                                        .background(.ultraThinMaterial, in: Capsule()).environment(\.colorScheme, .dark)
                                }.buttonStyle(.plain)
                            }
                        }.padding(22)
                    }.foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 18))
                HStack(spacing: 0) {
                    let size = model.limits.size(wall)
                    stat("渲染分辨率", wall.type == .web ? "自适应屏幕" : "\(Int(size.width)) × \(Int(size.height))", "display")
                    Divider().frame(height: 32)
                    stat("最大帧率", wall.type == .web ? "WebKit" : model.animated ? (model.limits.fps == 0 ? "原始帧率" : "\(model.limits.fps) fps") : "静态", "speedometer")
                    Divider().frame(height: 32)
                    stat("显示方式", wall.type == .web ? "网页布局" : model.effectiveFit ? "适应屏幕" : "填满屏幕", "aspectratio")
                }.padding(.vertical, 17).background(.background, in: RoundedRectangle(cornerRadius: 14))
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44)).foregroundStyle(accent)
                Text("还没有使用壁纸").font(.title3.bold())
                Button("前往壁纸库") { model.page = .library }
            }.frame(maxWidth: .infinity, minHeight: 300)
        }
    }
    func stat(_ label: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(label, systemImage: icon).foregroundStyle(.secondary).font(.callout)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity)
    }

    var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44)).foregroundStyle(accent)
            Text(model.busy ? "正在导入…" : "拖入视频、图片、网页或壁纸包").font(.title3.bold())
            Text("多文件网页请拖入整个文件夹").foregroundStyle(.secondary)

        }.frame(maxWidth: .infinity, minHeight: 300)
    }
    var library: some View {
        let visible = model.walls.filter { filter == nil || $0.type == filter }
        return VStack(alignment: .leading, spacing: 20) {
            HStack {
                Picker("类型", selection: $filter) {
                    Text("全部").tag(nil as Kind?)
                    ForEach(Kind.allCases, id: \.self) { kind in Text(kind.title).tag(Optional(kind)) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: inspected == nil ? 334 : 266)
                Spacer()
                Button { NSWorkspace.shared.open(Library.root) } label: {
                    if inspected == nil { Label("打开目录", systemImage: "folder") }
                    else { Image(systemName: "folder").accessibilityLabel("打开目录") }
                }.buttonStyle(.borderless)
            }
            if visible.isEmpty { empty }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Library.card.width, maximum: Library.card.width), spacing: 18)], alignment: .leading, spacing: 20) {
                ForEach(visible) { wall in
                    let selected = model.selected == wall.id
                    Button {
                        inspected = wall.id
                        model.select(wall)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Cover(wall: wall).frame(width: Library.card.width, height: Library.card.height)
                                .overlay(alignment: .topLeading) {
                                    Label(wall.type.title, systemImage: wall.type.icon).font(.caption).foregroundStyle(.white)
                                        .padding(.vertical, 4).padding(.horizontal, 8).background(.black.opacity(0.46), in: Capsule()).padding(10)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if selected {
                                        Label("使用中", systemImage: "checkmark.circle.fill")
                                            .font(.caption.bold()).foregroundStyle(.white)
                                            .padding(.vertical, 5).padding(.horizontal, 9)
                                            .background(accent, in: Capsule()).padding(10)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(inspected == wall.id ? accent : .clear, lineWidth: 3))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(wall.name).font(.headline).lineLimit(1)
                                Text(wall.dimensions).font(.caption).foregroundStyle(.secondary)
                            }.padding(.horizontal, 3)
                        }.frame(width: Library.card.width, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("选择 " + wall.name).help("切换壁纸并查看详情")
                }
            }
        }
    }

    @ViewBuilder var history: some View {
        let recent = model.recentWalls
        if recent.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 40)).foregroundStyle(accent)
                Text("还没有使用过的壁纸").font(.title3.bold())
                Button("前往壁纸库") { model.page = .library }
            }.frame(maxWidth: .infinity, minHeight: 300)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("最近使用").font(.headline).foregroundStyle(.secondary).id("history-top")
                ForEach(recent, id: \.wall.id) { item in
                    let wall = item.wall
                    let active = model.selected == wall.id
                    Button {
                        inspected = wall.id
                        model.select(wall)
                    } label: {
                        HStack(spacing: 13) {
                            Cover(wall: wall).frame(width: inspected == nil ? 154 : 96)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(wall.name).font(.headline).lineLimit(1)
                                Text(wall.type.title + "  ·  " + wall.dimensions)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Text(item.usedAt.formatted(date: .numeric, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if active {
                                Image(systemName: "checkmark.circle.fill").font(.title2)
                                    .foregroundStyle(accent).accessibilityLabel("使用中")
                            }
                        }.padding(11).background(.background, in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(inspected == wall.id ? accent : .clear, lineWidth: 2))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("切换到 " + wall.name)
                        .help("切换壁纸并查看详情")
                }
            }
        }
    }

    var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("播放与显示").font(.headline)
            VStack(spacing: 0) {
                row("最大帧率", "speedometer") {
                    Picker("最大帧率", selection: $model.fps) {
                        Text("原始帧率").tag(0)
                        ForEach([15, 24, 30, 48, 60, 90, 120], id: \.self) { Text("\($0) fps").tag($0) }
                    }.labelsHidden().frame(width: 166)
                }
                Divider()
                row("最大分辨率", "display") {
                    Picker("最大分辨率", selection: $model.lines) {
                        Text("原始分辨率").tag(0)
                        ForEach([480, 720, 1080, 1440, 2160], id: \.self) { Text(String($0) + "p").tag($0) }
                    }.labelsHidden().frame(width: 166)
                }
                Divider()
                row("显示方式", "aspectratio") {
                    Picker("显示方式", selection: $model.fit) {
                        Text("填满屏幕").tag(false)
                        Text("适应屏幕").tag(true)
                    }.labelsHidden().frame(width: 166)
                }
            }.padding(.horizontal, 18).background(.background, in: RoundedRectangle(cornerRadius: 14))
            Text("上限仅影响壁纸渲染，不改变原文件或播放速度。").font(.callout).foregroundStyle(.secondary)
            Text("通用").font(.headline).padding(.top, 10)
            VStack(spacing: 0) {
                row("开机自启（登录时）", "power") {
                    Toggle("开机自启", isOn: Binding(get: { model.login == .enabled || model.login == .requiresApproval },
                                                 set: model.setLogin)).labelsHidden().toggleStyle(.switch)
                }
                if model.login == .requiresApproval {
                    Button("前往系统设置允许登录项") { SMAppService.openSystemSettingsLoginItems() }.padding(.bottom, 12)
                }
                Divider()
                row("壁纸存储位置", "folder") {
                    Button("在访达中打开") { NSWorkspace.shared.open(Library.root) }
                }
            }.padding(.horizontal, 18).background(.background, in: RoundedRectangle(cornerRadius: 14))
        }.onAppear { model.login = SMAppService.mainApp.status }
    }

    func row<V: View>(_ label: String, _ icon: String, @ViewBuilder content: () -> V) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(accent)
            Text(label)
            Spacer()
            content()
        }.frame(height: 54)
    }
}

private struct WallpaperInspector: View {
    @ObservedObject var model: Model
    let wall: Wallpaper
    @State var name: String
    @State var summary: String
    @State private var editingAuthor = false
    @State private var authorName = ""
    @State private var personalSites = ""
    @State private var wallpaperSites = ""
    let close: () -> Void
    private var edited: Bool {
        name != wall.name || summary != (wall.summary ?? "")
    }

    private func siteEditor(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium))
            TextEditor(text: text)
                .font(.body)
                .disableAutocorrection(true)
                .scrollContentBackground(.hidden)
                .padding(.vertical, 4).frame(height: 66)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder private func links(_ title: String, _ sites: [String]) -> some View {
        if !sites.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                ForEach(sites, id: \.self) { address in
                    if let url = URL(string: address) {
                        Link(destination: url) {
                            Label(address, systemImage: "arrow.up.right.square").lineLimit(1).truncationMode(.middle)
                        }.help(address)
                    }
                }
            }
        }
    }

    @ViewBuilder private var authorSection: some View {
        if editingAuthor {
            TextField("作者", text: $authorName, prompt: Text("作者名字（可选）"))
                .textFieldStyle(.roundedBorder)
            siteEditor("作者个人网站", text: $personalSites)
            siteEditor("壁纸网站", text: $wallpaperSites)
            Text("每行一个网址，按回车换行。留空后不显示。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { editingAuthor = false }
                Button("保存作者和网站") {
                    do {
                        let author = try Author(name: authorName,
                            websites: personalSites.components(separatedBy: .newlines),
                            wallpaperWebsites: wallpaperSites.components(separatedBy: .newlines))
                        try model.save(wall, name: wall.name, summary: wall.summary ?? "", author: author)
                        editingAuthor = false
                    } catch { model.alert(error.localizedDescription) }
                }.buttonStyle(.borderedProminent)
            }
        } else {
            if let author = wall.author {
                if !author.name.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text("作者").foregroundStyle(.secondary)
                        Text(author.name).textSelection(.enabled)
                    }
                }
                links("作者个人网站", author.websites)
                links("壁纸网站", author.wallpaperWebsites)
            }
            Button {
                authorName = wall.author?.name ?? ""
                personalSites = wall.author?.websites.joined(separator: "\n") ?? ""
                wallpaperSites = wall.author?.wallpaperWebsites.joined(separator: "\n") ?? ""
                editingAuthor = true
            } label: {
                Label("编辑作者和网站", systemImage: "pencil").frame(maxWidth: .infinity)
            }
        }
    }

    private func choice<T>(_ key: WritableKeyPath<Wallpaper, T?>) -> Binding<T?> {
        Binding(get: { wall[keyPath: key] }, set: { value in model.setOption(wall, key, value) })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("壁纸详情").font(.title3.bold())
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("关闭详情").help("关闭详情")
            }.padding(.horizontal, 20).padding(.top, 39).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Cover(wall: wall).clipShape(RoundedRectangle(cornerRadius: 11))
                    Text(wall.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    HStack {
                        Text("壁纸信息").font(.headline)
                        Spacer()
                        if edited {
                            Button("还原") {
                                name = wall.name
                                summary = wall.summary ?? ""
                            }
                            Button("保存") {
                                do {
                                    try model.save(wall, name: name, summary: summary)
                                    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                                    summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
                                } catch { model.alert(error.localizedDescription) }
                            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }.controlSize(.small)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow { Text("名称"); TextField("壁纸名称", text: $name) }
                        GridRow { Text("简介"); TextField("可选", text: $summary, axis: .vertical).lineLimit(1...3) }
                    }.textFieldStyle(.roundedBorder)
                    authorSection
                    Divider()
                    if wall.type == .web {
                        Text("网页主文件").font(.headline)
                        Label(wall.file, systemImage: "globe").lineLimit(2).foregroundStyle(.secondary)
                    } else {
                        Text("显示设置").font(.headline)
                        VStack(spacing: 8) {
                            Picker("显示方式", selection: choice(\.displayFit)) {
                                Text("跟随全局").tag(nil as Bool?)
                                Text("填满屏幕").tag(Optional(false))
                                Text("适应屏幕").tag(Optional(true))
                            }
                            if wall.type != .image {
                                Picker("最大帧率", selection: choice(\.maxFPS)) {
                                    Text("跟随全局").tag(nil as Int?)
                                    Text("原始帧率").tag(Optional(0))
                                    ForEach([15, 24, 30, 48, 60, 90, 120], id: \.self) { Text("\($0) fps").tag(Optional($0)) }
                                }
                            }
                            Picker("最大分辨率", selection: choice(\.maxLines)) {
                                Text("跟随全局").tag(nil as Int?)
                                Text("原始分辨率").tag(Optional(0))
                                ForEach([480,720,1080,1440,2160], id: \.self) { Text(String($0) + "p").tag(Optional($0)) }
                            }
                        }.pickerStyle(.menu)
                    }
                    Button { model.export(wall) } label: {
                        Label("导出 WPKG", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }.disabled(edited || editingAuthor || model.busy).help(edited || editingAuthor ? "请先保存信息" : "导出壁纸和全部资源")
                    HStack {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([wall.url]) } label: {
                            Label("在访达中显示", systemImage: "folder")
                        }
                        Spacer()
                        Button(role: .destructive) { model.remove(wall) } label: {
                            Label("移到废纸篓", systemImage: "trash").foregroundStyle(.red)
                        }
                    }.buttonStyle(.borderless).padding(.top, 5)
                }.padding(.horizontal, 20).padding(.bottom, 14)
            }
        }.frame(width: 302).background(.regularMaterial)
    }
}
