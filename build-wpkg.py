#!/usr/bin/env python3
"""Build a MacWallPaper package with Python's standard library."""
import argparse
import json
import tempfile
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

DEFAULTS = ("index.html", "wallpaper.mp4", "wallpaper.png", "wallpaper.jpg",
            "wallpaper.gif", "wallpaper.jpeg", "index.htm")


def resources(root, directory):
    for path in sorted(directory.iterdir()):
        if path.name in {".DS_Store", ".git", "__MACOSX"} or path.name.startswith("._"):
            continue
        if path.is_symlink() or ":" in path.name or "\\" in path.name:
            raise ValueError(f"资源路径无效或包含符号链接：{path}")
        if path.is_dir():
            yield from resources(root, path)
        elif path.is_file():
            yield path.relative_to(root).as_posix(), path
        else:
            raise ValueError(f"不支持特殊文件：{path}")


def build(source, output):
    if source.is_symlink() or not source.is_dir():
        raise ValueError(f"请选择壁纸目录：{source}")
    source = source.resolve()
    if output.suffix.lower() != ".wpkg" or source in output.resolve().parents:
        raise ValueError("请将 .wpkg 文件保存到源目录之外。")
    files = dict(resources(source, source))
    manifest = files.get("wallpaper.json")
    if manifest and manifest.stat().st_size > 1024 * 1024:
        raise ValueError("wallpaper.json 超过 1 MB。")
    info = json.loads(manifest.read_text(encoding="utf-8")) if manifest else {}
    if not isinstance(info, dict):
        raise ValueError("wallpaper.json 应为 JSON 对象。")
    entry = next((info[k] for k in ("main", "file", "entry") if info.get(k) is not None),
                 next((name for name in DEFAULTS if name in files), None))
    if (not isinstance(entry, str) or entry not in files
            or entry.lower() in {"wallpaper.json", "preview.png"}):
        raise ValueError("找不到有效的壁纸入口，请检查 wallpaper.json 的 main 字段。")
    generated = None if manifest else json.dumps({"name": source.name, "main": entry},
                                                  ensure_ascii=False).encode("utf-8")
    size = sum(path.stat().st_size for path in files.values()) + len(generated or b"")
    if len(files) + int(not manifest) > 20000 or size > 8 * 1024**3:
        raise ValueError("壁纸包不能超过 20000 个文件或 8 GB。")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as folder:
        temp = Path(folder) / "package.wpkg"
        with ZipFile(temp, "w", compression=ZIP_DEFLATED) as archive:
            if generated:
                archive.writestr("wallpaper.json", generated)
            for name, path in files.items():
                archive.write(path, name)
        temp.replace(output)
    print(f"已生成 {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="将一个壁纸目录打包为 WPKG。")
    parser.add_argument("source", type=Path, help="壁纸目录")
    parser.add_argument("output", type=Path, nargs="?", help="输出文件，默认为 dist/<目录名>.wpkg")
    args = parser.parse_args()
    output = args.output or Path(__file__).resolve().parent / "dist" / (args.source.resolve().name + ".wpkg")
    try:
        build(args.source, output)
    except (OSError, ValueError) as error:
        parser.exit(1, f"打包失败：{error}\n")
