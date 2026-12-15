import AppKit
import ServiceManagement

@MainActor extension Model {
    func uninstall() {
        guard !busy else { return }
        let app = Bundle.main.bundleURL
        guard confirmUninstall("卸载 MacWallPaper？",
                               "将退出并删除当前应用，移除登录项、壁纸库、历史记录、设置和缓存。库外的原始文件会保留。",
                               "继续") else { return }
        guard confirmUninstall("确认永久删除应用和全部数据？",
                               "壁纸库中的副本将直接删除，无法从废纸篓恢复。请先导出需要保留的壁纸。\n\n\(app.path)",
                               "确认卸载"), !busy else { return }

        let service = SMAppService.mainApp
        var removedLogin = false
        do {
            guard Bundle.main.bundleIdentifier == Library.identifier else {
                throw Problem("无法确认应用身份，已取消卸载。")
            }
            let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            try Uninstaller.start(app: app, library: library, identifier: Library.identifier) {
                if service.status == .enabled || service.status == .requiresApproval {
                    try service.unregister()
                    removedLogin = true
                }
            }
            NSApp.terminate(nil)
        } catch {
            if removedLogin { try? service.register() }
            login = service.status
            alert("无法启动卸载：\(error.localizedDescription)")
        }
    }

    private func confirmUninstall(_ title: String, _ detail: String, _ action: String) -> Bool {
        let ask = NSAlert()
        ask.alertStyle = .critical
        ask.messageText = title
        ask.informativeText = detail
        ask.addButton(withTitle: "取消").keyEquivalent = "\r"
        ask.addButton(withTitle: action).hasDestructiveAction = true
        return ask.runModal() == .alertSecondButtonReturn
    }
}

enum Uninstaller {
    // Keep the helper outside the bundle. Only pass paths as arguments, never as shell code.
    private static let script = #"""
    set -eu
    trap '' HUP
    trap '/bin/rm -f "$0"' EXIT
    parent=$1 app=$2 identity=$3 library=$4 id=$5
    fail() {
        /usr/bin/osascript -e 'display alert "MacWallPaper 卸载未完成" message "请检查应用和数据目录的访问权限。" as critical'
        exit 1
    }

    # Wait through applicationWillTerminate, including its last settings write.
    while kill -0 "$parent" 2>/dev/null; do /bin/sleep 0.1; done
    [ "$(/usr/bin/stat -f '%d:%i' "$app")" = "$identity" ] || fail
    [ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$id" ] || fail
    /bin/rm -rf "$app" || fail

    /usr/bin/defaults delete "$id" 2>/dev/null || true
    /bin/rm -rf "$library/Application Support/$id" "$library/Caches/$id" \
        "$library/Preferences/$id.plist" "$library/WebKit/$id" \
        "$library/HTTPStorages/$id" "$library/HTTPStorages/$id.binarycookies" \
        "$library/Saved Application State/$id.savedState" || fail
    """#

    @discardableResult
    static func start(app: URL, library: URL, identifier: String,
                      beforeLaunch: () throws -> Void) throws -> URL {
        let fm = FileManager.default
        let attributes = try fm.attributesOfItem(atPath: app.path)
        guard app.pathExtension == "app", attributes[.type] as? FileAttributeType == .typeDirectory,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber,
              fm.isDeletableFile(atPath: app.path), !app.pathComponents.contains("AppTranslocation") else {
            throw Problem("当前应用无法删除。请从可写的“应用程序”文件夹中运行。")
        }
        let file = fm.temporaryDirectory.appendingPathComponent("MacWallPaper-\(UUID()).sh")
        try Data(script.utf8).write(to: file, options: .withoutOverwriting)
        do {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = [file.path, String(getpid()), app.path, "\(device):\(inode)", library.path, identifier]
            task.currentDirectoryURL = fm.temporaryDirectory
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try beforeLaunch()
            try task.run()
            return file
        } catch {
            try? fm.removeItem(at: file)
            throw error
        }
    }
}
