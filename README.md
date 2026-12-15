# MacWallPaper

使用 Swift、AppKit、SwiftUI、AVFoundation 和 WebKit 编写的 macOS 动态壁纸应用。支持 macOS 13 及以上版本，本地默认构建通用版。

## 下载

在 [GitHub Releases](https://github.com/yinhe2015/MacWallPaper/releases/latest) 下载 `MacWallPaper.dmg`。同一份通用安装包支持 Apple 芯片（arm64）和 Intel（x86_64）Mac。将应用拖到“应用程序”后打开，点击菜单栏图标，选择“控制面板”。发布包使用临时签名，未经 Apple 公证。

## 构建

在安装 Xcode 命令行工具的 Mac 上进入项目目录，使用同一个脚本。直接双击 `build.command` 等同于无参数构建。

| 命令 | 结果 |
| --- | --- |
| `./build.command` | 仅构建 `dist/MacWallPaper.app`，不安装、不启动，不改变已有 DMG |
| `./build.command -i` 或 `./build.command --install` | 另将应用复制到 `/Applications/MacWallPaper.app` |
| `./build.command -d` 或 `./build.command --dmg` | 另生成带拖拽安装背景的 `dist/MacWallPaper.dmg` |
| `./build.command -i -d` | 一次编译，同时安装和打包 |

更新前退出正在使用的安装副本。打包前推出同名安装盘。生成 DMG 时脚本会通过访达设置窗口、背景和图标位置，系统可能要求允许终端控制访达。签名默认为本地临时签名，可通过 `SIGN_IDENTITY` 指定签名身份，脚本不执行公证。

### 单独构建 WPKG

使用 Python 3 运行独立脚本，无需安装第三方依赖。每次打包一个壁纸目录，可选第二个参数指定输出文件。以下命令在项目根目录运行。

```bash
./build-wpkg.py Examples/Aurora
./build-wpkg.py "/路径/我的壁纸" "dist/我的壁纸.wpkg"
```

默认输出到项目的 `dist/<目录名>.wpkg`。脚本保留目录结构和已有的 `wallpaper.json`。如果没有配置文件，会按下文的默认入口顺序查找主文件，并仅在包内生成配置。请将输出文件放在源目录之外。脚本跳过 Git 和访达元数据，拒绝符号链接和特殊文件。`build.command` 只负责应用和 DMG，不会生成或更新 WPKG。

## 发布

单独构建时可执行 `ARCH=arm64 ./build.command -d` 或 `ARCH=x86_64 ./build.command -d`。本地输出路径相同，请在下一次构建前另存安装包。

每次推送到 `main` 都会自动构建并发布，无需手动打标签。工作流读取 `Info.plist` 的 `CFBundleShortVersionString`（格式为 `主版本.次版本.修订号`）。新版本会创建对应的 GitHub Release。同一版本再次构建时，更新该 Release 的安装包、同名示例包和发布说明。发布说明包含各附件的 SHA-256 和本次构建的提交号。

GitHub Actions 在一台 Apple 芯片 Mac 上分别编译 arm64 和 x86_64，用 `lipo` 合并为通用程序并签名。工作流挂载安装包，验证两种架构和签名后，上传 `MacWallPaper.dmg`。工作流单独对 `Examples/` 下的每个一级目录运行 `build-wpkg.py`，将生成的 `.wpkg` 一起上传到同一个 Release。也可以在 Actions 页面手动运行，选择非主分支时只保存测试产物。

## 使用

直接打开应用和登录自启时，程序会静默恢复上次的壁纸并显示菜单栏图标。首次安装的壁纸库为空。左键或右键点击菜单栏的风景图标均会显示下拉菜单，选择“控制面板”打开窗口。暂停和播放时图标保持不变。双击 WPKG 文件会直接导入，不会自动打开窗口。

只有“壁纸库”页面显示“导入壁纸”按钮。可选择一个或多个本地文件，或拖进窗口。导入后自动应用第一项。点击壁纸卡片会立即切换桌面并打开右侧详情栏。再次点击当前壁纸只查看详情，不会重新开始播放。视频、GIF 和网页的暂停与继续按钮位于首页预览右下角。名称、简介、作者和网站默认只读。点击下方的“编辑”可一起修改这些信息。作者个人网站和壁纸网站都支持多个网址，按回车换行。名称必填，其他项目留空后会隐藏。点击“保存”提交全部修改，或点“取消”放弃本次修改。右侧还可以在访达中显示该文件或将库中的副本移到废纸篓。

视频、图片和 GIF 的显示方式、帧率和分辨率可以为每张壁纸单独设置。选择“跟随全局”使用左下角设置页中的值。单张壁纸的显示设置自动保存，正在使用的壁纸会立即更新。

左侧的“历史壁纸”按最近使用时间排列，每张壁纸只显示一次。点击记录会立即切换，原记录移到最上方并展开详情。应用启动时恢复上次使用的壁纸，不会重复写入历史。如果上次的壁纸已删除，会优先使用历史中仍可用的壁纸。

关闭控制面板后仍会播放。从菜单栏的下拉菜单可以暂停、继续或退出。退出后恢复系统桌面。设置位于侧栏底部，可调整帧率和渲染分辨率上限、填满或适应屏幕，以及登录时自动启动。自启默认关闭。视频静音循环，GIF 按帧延时循环。更改渲染上限不会重新编码原文件。

## 网页壁纸与 WPKG

可从 [GitHub Releases](https://github.com/yinhe2015/MacWallPaper/releases/latest) 下载示例 `.wpkg` 并导入，也可以将源码中的 [Examples/Aurora 文件夹](Examples/Aurora) 整体拖入壁纸库。示例使用独立的 CSS、JavaScript 和 SVG。

网页壁纸切换时先显示本地预览，等桌面可见且网页绘制后再显示动画。同一显示器调整布局会保留网页状态。应用最多预热一个空白 WebKit 实例，预热不会运行未选中的壁纸脚本。

- 自包含网页可直接拖入单个 HTML 文件。引用其他资源时，请拖入整个文件夹，使用 UTF-8 编码和相对路径。网页由 WebKit 自适应屏幕，按本地资源设计，请将外部依赖一并放进文件夹。
- 文件夹可以省略配置。默认按顺序寻找 `index.html`、`wallpaper.mp4`、`wallpaper.png`、`wallpaper.jpg`、`wallpaper.gif`、`wallpaper.jpeg`、`index.htm`。
- 只读取根目录的 `wallpaper.json`。若指定 `main`，即使有 `index.html` 也优先使用指定的相对路径。入口不存在时会提示错误。保存到壁纸库和重新导出时，入口统一写为 `file`，导入时也支持这个字段。
- 右侧详情栏可导出 WPKG。也可将 `wallpaper.json` 和资源一起压缩为 ZIP，扩展名可用 `.wpkg` 或 `.zip`。压缩包必须包含 `wallpaper.json`，可外套一层目录。仅打包需要分享的文件，避免放入私密资料。根目录的 `preview.png` 留给应用生成。
- 请只导入可信来源的网页。导入时会执行网页脚本以生成预览。网页暂停时显示当前画面的快照，恢复后回到实时页面。

例如，以下配置会加载同一目录下的 `pages/start.html`。作者信息可选。`author.websites` 保存作者个人网站，兼容旧版网址。`author.wallpaperWebsites` 保存壁纸网站。

```json
{
  "name": "星空",
  "type": "web",
  "main": "pages/start.html",
  "author": {
    "name": "小星",
    "websites": ["https://example.com", "https://example.org"],
    "wallpaperWebsites": ["https://example.com/starry-night"]
  }
}
```

## 数据

应用标识符为 `cn.yinhe.mac-wall-paper`。数据根目录是 `~/Library/Application Support/cn.yinhe.mac-wall-paper/`。根目录中的 `setting.json` 保存全局设置和窗口位置。`history.json` 中的 `current` 保存当前壁纸 ID，`entries` 按最近使用顺序保存壁纸 ID 和时间。每次成功切换后立即写入。旧版 `settings.json` 会在首次启动时自动迁移。登录项由 macOS 管理。每张壁纸保存在 `Wallpapers/<UUID>/` 下。应用包和安装包都不包含用户素材。应用升级会保留壁纸库。

- `wallpaper.json` 保存名称、可选简介、类型（`video`、`image`、`gif`、`web`）、可选作者和网站、文件名、尺寸、创建时间、适用的视频信息以及可选的单张壁纸显示设置。
- `wallpaper.<扩展名>` 是单文件媒体的素材副本。网页和文件夹导入会保留所需的目录结构。移动导入前的源文件不影响播放。
- `preview.png` 是 304 × 171 像素的居中裁切预览，尺寸与壁纸库卡片一致，视频和 GIF 取首帧。

## 卸载

在“控制面板”选择“设置”，滚动到底部点击红色的“🗑卸载本程序”。两次确认均可取消。确认卸载后，程序会移除登录项并启动独立的卸载进程。卸载进程等待主程序退出，删除当前运行的应用副本、当前用户的壁纸库、历史记录、设置和缓存，最后删除自身。

壁纸库中的副本会直接删除，无法从废纸篓恢复。请提前导出需要保留的壁纸。库外的源文件和导出的壁纸包会保留。
