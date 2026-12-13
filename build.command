#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
    cat <<'HELP'
用法  ./build.command [-i | --install] [-d | --dmg]
默认  仅构建 dist/MacWallPaper.app
  -i, --install  同时安装到 /Applications
  -d, --dmg      同时生成 dist/MacWallPaper.dmg
  -h, --help     显示帮助
可组合使用 -i -d 或 -id，只编译一次。
环境变量 ARCH 可指定 arm64 或 x86_64，默认为 universal。
HELP
}
install=0
dmg=0
for flag in "$@"; do
    case "$flag" in
        -i|--install) install=1 ;;
        -d|--dmg) dmg=1 ;;
        -id|-di) install=1; dmg=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "不支持的参数 $flag" >&2; usage >&2; exit 2 ;;
    esac
done

case "${ARCH:-universal}" in
    universal) archs=(arm64 x86_64) ;;
    arm64|x86_64) archs=("$ARCH") ;;
    *) echo "不支持的架构 $ARCH" >&2; exit 2 ;;
esac
name=MacWallPaper
mount="/Volumes/$name"
if [[ $dmg == 1 && -e "$mount" ]]; then
    echo "请先推出已挂载的 MacWallPaper 安装盘。" >&2
    exit 1
fi
mkdir -p dist
stage="$(mktemp -d "${TMPDIR:-/tmp}/cn.yinhe.mac-wall-paper.XXXXXX")"
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then hdiutil detach "$mount" || return; fi
    /usr/bin/find "$stage" -depth -delete
}
trap cleanup EXIT
bundle="$stage/$name.app"
mkdir -p "$bundle/Contents/"{MacOS,Resources} "$stage/$name.iconset"
xcrun swift Packaging/Artwork.swift "$stage" "$dmg"
iconutil -c icns "$stage/$name.iconset" -o "$bundle/Contents/Resources/$name.icns"
binaries=()
for arch in "${archs[@]}"; do
    xcrun swiftc -I Sources/CArchive -O -whole-module-optimization -target "$arch-apple-macos13.0" wallpaper_mac.swift Sources/*.swift -o "$stage/$arch"
    binaries+=("$stage/$arch")
done
if [[ ${#binaries[@]} -eq 1 ]]; then
    cp "${binaries[0]}" "$bundle/Contents/MacOS/$name"
else
    xcrun lipo -create "${binaries[@]}" -output "$bundle/Contents/MacOS/$name"
fi
cp Info.plist "$bundle/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$bundle"
codesign --verify --strict "$bundle"

publish_app() {
    local src="$1" dest="$2" backup="$stage/$3"
    if [[ -e "$dest" ]]; then
        local identifier
        identifier="$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")"
        if [[ -L "$dest" || ( "$identifier" != cn.yinhe.mac-wall-paper && "$identifier" != local.yinhe.MacWallPaper ) ]]; then
            echo "同名位置已被占用，保留 $dest" >&2
            return 1
        fi
        mv "$dest" "$backup"
    fi
    if ! mv "$src" "$dest"; then
        if [[ -d "$backup" ]]; then mv "$backup" "$dest"; fi
        return 1
    fi
}
app="$PWD/dist/$name.app"
publish_app "$bundle" "$app" old-build
echo "已构建 $app"
if [[ $install == 1 ]]; then
    target="/Applications/$name.app"
    if [[ -e "$target" ]] && pgrep -f "^$target/Contents/MacOS/$name([[:space:]]|$)" >/dev/null; then
        echo "请先从菜单栏退出 MacWallPaper，再更新正在使用的安装副本。" >&2
        exit 1
    fi
    ditto "$app" "$stage/install.app"
    codesign --verify --strict "$stage/install.app"
    publish_app "$stage/install.app" "$target" old-install
    echo "已安装 $target"
fi
if [[ $dmg == 0 ]]; then exit 0; fi

tiffutil -cathidpicheck "$stage/background1.png" "$stage/background2.png" -out "$stage/background.tiff"
hdiutil create -quiet -size 48m -fs HFS+ -volname "$name" "$stage/write.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$mount" "$stage/write.dmg"
mounted=1
ditto "$app" "$mount/$name.app"
ln -s /Applications "$mount/Applications"
mkdir "$mount/.background"
cp "$stage/background.tiff" "$mount/.background/"
if [[ "${HEADLESS_DMG:-0}" == 1 ]]; then
    python3 Packaging/layout_ci.py "$mount"
else
    osascript Packaging/Layout.applescript "$name"
fi
for i in {1..15}; do
    if [[ -s "$mount/.DS_Store" ]]; then break; fi
    sleep 1
done
[[ -s "$mount/.DS_Store" ]] || { echo "访达未保存窗口布局"; exit 1; }
sync
hdiutil detach "$mount"
mounted=0
hdiutil convert -quiet "$stage/write.dmg" -format UDZO -imagekey zlib-level=9 -o "$stage/$name.dmg"
hdiutil verify -quiet "$stage/$name.dmg"
mv -f "$stage/$name.dmg" "dist/$name.dmg"
echo "已生成 $PWD/dist/$name.dmg"
