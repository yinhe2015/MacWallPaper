# MacWallPaper

使用 Swift、AppKit、SwiftUI 和 AVFoundation 编写的 macOS 菜单栏壁纸应用。支持 macOS 13 及以上版本，本地默认构建通用版。

## 下载

在 [GitHub Releases](https://github.com/yinhe2015/MacWallPaper/releases/latest) 下载对应安装包。Apple 芯片（M 系列）使用 `MacWallPaper-arm64.dmg`，Intel Mac 使用 `MacWallPaper-x86_64.dmg`。将应用拖到“应用程序”后打开，点击菜单栏图标即可进入控制面板。发布包使用临时签名，未经 Apple 公证。

## 构建

在安装 Xcode 命令行工具的 Mac 上进入项目目录，使用同一个脚本。直接双击 `build.command` 等同于无参数构建。

| 命令 | 结果 |
| --- | --- |
| `./build.command` | 仅构建 `dist/MacWallPaper.app`，不安装、不启动，不改变已有 DMG |
| `./build.command -i` 或 `./build.command --install` | 另将应用复制到 `/Applications/MacWallPaper.app` |
| `./build.command -d` 或 `./build.command --dmg` | 另生成带拖拽安装背景的 `dist/MacWallPaper.dmg` |
| `./build.command -i -d` | 一次编译，同时安装和打包 |

更新前退出正在使用的安装副本。打包前推出同名安装盘。生成 DMG 时脚本会通过访达设置窗口、背景和图标位置，系统可能要求允许终端控制访达。签名默认为本地临时签名，可通过 `SIGN_IDENTITY` 指定签名身份，脚本不执行公证。

## 发布

单独构建时可执行 `ARCH=arm64 ./build.command -d` 或 `ARCH=x86_64 ./build.command -d`。本地输出路径相同，请在下一次构建前另存安装包。

发布新版本时，更新 `Info.plist` 中的版本号并提交，然后推送匹配的版本标签。例如版本号为 `2.2.1` 时使用 `v2.2.1`。GitHub Actions 在 Apple 芯片与 Intel 两台 macOS 运行器上分别构建，挂载 DMG 并验证架构与签名。两项检查均通过后，工作流创建 Release 并上传两个安装包和 `SHA256SUMS.txt`。也可以从 Actions 页面选择分支手动试构建，分支构建只保留构建产物。

## 使用

直接打开应用和登录自启时，程序会静默恢复上次的壁纸并显示菜单栏图标。首次安装的壁纸库为空。左键点击菜单栏图标打开控制面板，右键点击显示快捷菜单。只有“壁纸库”页面显示“导入壁纸”按钮。可选择一个或多个本地文件，或拖进窗口。导入后自动应用第一项。点击壁纸卡片会立即切换桌面并打开右侧详情栏。再次点击当前壁纸只查看详情，不会重新开始播放。视频和 GIF 的暂停与继续按钮位于首页预览右下角。修改名称和简介后点“保存”。右侧还可以在访达中显示该文件或将库中的副本移到废纸篓。

显示方式、帧率和分辨率可以为每张壁纸单独设置。选择“跟随全局”使用左下角设置页中的值。单张壁纸的显示设置自动保存，正在使用的壁纸会立即更新。

左侧的“历史壁纸”按最近使用时间排列，每张壁纸只显示一次。点击记录会立即切换，原记录移到最上方并展开详情。应用启动时恢复上次使用的壁纸，不会重复写入历史。如果上次的壁纸已删除，会优先使用历史中仍可用的壁纸。

关闭控制面板后仍会播放。右键点击菜单栏图标可以进入“控制面板”、暂停、继续或退出。退出后恢复系统桌面。设置位于侧栏底部，可调整帧率和渲染分辨率上限、填满或适应屏幕，以及登录时自动启动。自启默认关闭。视频静音循环，GIF 按帧延时循环。更改渲染上限不会重新编码原文件。

## 数据

应用标识符为 `cn.yinhe.mac-wall-paper`。数据根目录是 `~/Library/Application Support/cn.yinhe.mac-wall-paper/`。根目录中的 `setting.json` 保存全局设置和窗口位置。`history.json` 中的 `current` 保存当前壁纸 ID，`entries` 按最近使用顺序保存壁纸 ID 和时间。每次成功切换后立即写入。旧版 `settings.json` 会在首次启动时自动迁移。登录项由 macOS 管理。每张壁纸保存在 `Wallpapers/<UUID>/` 下。应用包和安装包都不包含用户素材。应用升级会保留壁纸库。

- `wallpaper.json` 保存名称、可选简介、类型（`video`、`image`、`gif`）、文件名、尺寸、创建时间、适用的视频信息以及可选的单张壁纸显示设置。
- `wallpaper.<扩展名>` 是素材副本。移动导入前的源文件不影响播放。
- `preview.png` 是 304 × 171 像素的居中裁切预览，尺寸与壁纸库卡片一致，视频和 GIF 取首帧。
