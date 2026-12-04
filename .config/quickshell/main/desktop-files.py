#!/usr/bin/env python3
"""Backend helper for HaDE Desktop Files (~/Desktop) icons & actions."""
import configparser
import json
import mimetypes
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

HOME = Path.home()
LAYOUT_FILE = HOME / ".config/quickshell/main/desktop-layout.json"
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
ARCHIVE_EXTS = {".zip", ".tar", ".gz", ".bz2", ".xz", ".zst", ".7z", ".rar"}
CODE_EXTS = {".py", ".js", ".ts", ".qml", ".c", ".cpp", ".h", ".rs", ".go", ".lua", ".sh", ".json", ".toml", ".yaml", ".yml", ".css", ".html"}


def get_desktop_dir() -> Path:
    user_dirs = HOME / ".config/user-dirs.dirs"
    if user_dirs.is_file():
        try:
            for line in user_dirs.read_text(encoding="utf-8").splitlines():
                m = re.match(r'^XDG_DESKTOP_DIR="(.+)"$', line.strip())
                if m:
                    raw = m.group(1).replace("$HOME", str(HOME))
                    p = Path(raw)
                    if p.exists():
                        return p
        except OSError:
            pass
    d = HOME / "Desktop"
    d.mkdir(parents=True, exist_ok=True)
    return d


def load_layout() -> dict:
    if LAYOUT_FILE.is_file():
        try:
            data = json.loads(LAYOUT_FILE.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                return data
        except (OSError, ValueError):
            pass
    return {}


def save_layout(layout: dict):
    LAYOUT_FILE.parent.mkdir(parents=True, exist_ok=True)
    LAYOUT_FILE.write_text(json.dumps(layout, ensure_ascii=False, indent=2), encoding="utf-8")


def parse_desktop_file(path: Path) -> dict | None:
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read(path, encoding="utf-8")
    except (OSError, configparser.Error):
        return None
    if not cp.has_section("Desktop Entry"):
        return None
    sec = cp["Desktop Entry"]
    if sec.get("Hidden", "").lower() == "true" or sec.get("NoDisplay", "").lower() == "true":
        return None
    name = sec.get("Name[ja]") or sec.get("Name") or path.stem
    icon = sec.get("Icon") or "application-x-executable"
    entry_type = sec.get("Type", "Application")
    return {
        "displayName": name,
        "icon": icon,
        "entryType": entry_type,
        "exec": sec.get("Exec", ""),
        "url": sec.get("URL", ""),
        "terminal": sec.get("Terminal", "").lower() == "true",
        "pathField": sec.get("Path", ""),
    }


def icon_for_path(path: Path, is_dir: bool) -> tuple[str, bool]:
    if is_dir:
        return "folder", False
    ext = path.suffix.lower()
    if ext in IMAGE_EXTS:
        return "image-x-generic", True
    if ext == ".pdf":
        return "application-pdf", False
    if ext in ARCHIVE_EXTS:
        return "package-x-generic", False
    if ext in CODE_EXTS:
        return "text-x-script", False
    mime, _ = mimetypes.guess_type(str(path))
    if mime:
        if mime.startswith("video/"):
            return "video-x-generic", False
        if mime.startswith("audio/"):
            return "audio-x-generic", False
        if mime.startswith("image/"):
            return "image-x-generic", False
        if mime.startswith("text/"):
            return "text-x-generic", False
    if os.access(path, os.X_OK):
        return "application-x-executable", False
    return "text-x-generic", False


def scan_entries(desktop_dir: Path) -> list[dict]:
    items = []
    if not desktop_dir.is_dir():
        return items
    for entry in sorted(desktop_dir.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower())):
        name = entry.name
        if name.startswith(".") or name.endswith("~"):
            continue
        is_dir = entry.is_dir()
        is_desktop = (not is_dir) and entry.suffix.lower() == ".desktop"
        is_image = False
        display_name = name
        icon = "text-x-generic"
        if is_desktop:
            parsed = parse_desktop_file(entry)
            if parsed is None:
                continue
            display_name = parsed["displayName"]
            icon = parsed["icon"]
        else:
            icon, is_image = icon_for_path(entry, is_dir)
        items.append({
            "name": name,
            "path": str(entry),
            "displayName": display_name,
            "icon": icon,
            "isDir": is_dir,
            "isDesktop": is_desktop,
            "isImage": is_image,
        })
    return items


def next_free_slot(occupied: set[tuple[int, int]], max_rows: int) -> tuple[int, int]:
    rows = max(1, max_rows)
    col = 0
    while True:
        for row in range(rows):
            if (col, row) not in occupied:
                return col, row
        col += 1


def cmd_list(max_rows: int):
    desktop_dir = get_desktop_dir()
    items = scan_entries(desktop_dir)
    layout = load_layout()
    valid_names = {it["name"] for it in items}
    cleaned = {k: v for k, v in layout.items() if k in valid_names and isinstance(v, list) and len(v) == 2}
    changed = cleaned != layout

    occupied: set[tuple[int, int]] = set()
    for it in items:
        pos = cleaned.get(it["name"])
        if pos is not None:
            c, r = max(0, int(pos[0])), max(0, int(pos[1]))
            if (c, r) not in occupied:
                occupied.add((c, r))
                it["col"], it["row"] = c, r
                continue
        c, r = next_free_slot(occupied, max_rows)
        occupied.add((c, r))
        it["col"], it["row"] = c, r
        cleaned[it["name"]] = [c, r]
        changed = True

    if changed:
        save_layout(cleaned)

    print(json.dumps({
        "desktopDir": str(desktop_dir),
        "items": items,
    }, ensure_ascii=False))


def cmd_save_pos(name: str, col: int, row: int):
    col = max(0, col)
    row = max(0, row)
    layout = load_layout()
    old_pos = layout.get(name)
    # If another icon occupies (col, row), swap it with old_pos
    for other, pos in list(layout.items()):
        if other != name and isinstance(pos, list) and len(pos) == 2 and pos[0] == col and pos[1] == row:
            if old_pos is not None:
                layout[other] = old_pos
            else:
                layout[other] = [col, row + 1]
            break
    layout[name] = [col, row]
    save_layout(layout)


def cmd_sort(mode: str, max_rows: int):
    desktop_dir = get_desktop_dir()
    items = scan_entries(desktop_dir)
    if mode == "type":
        items.sort(key=lambda it: (
            0 if it["isDir"] else (1 if it["isDesktop"] else 2),
            Path(it["name"]).suffix.lower(),
            it["displayName"].lower(),
        ))
    else:
        items.sort(key=lambda it: (not it["isDir"], it["displayName"].lower()))

    rows = max(1, max_rows)
    layout = {}
    for idx, it in enumerate(items):
        col = idx // rows
        row = idx % rows
        layout[it["name"]] = [col, row]
    save_layout(layout)
    cmd_list(max_rows)


def cmd_open(path_str: str):
    p = Path(path_str)
    if not p.exists():
        return
    if p.is_file() and p.suffix.lower() == ".desktop":
        parsed = parse_desktop_file(p)
        if parsed:
            if parsed["entryType"] == "Link" and parsed["url"]:
                subprocess.Popen(["xdg-open", parsed["url"]], start_new_session=True,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return
            exec_cmd = parsed["exec"]
            if exec_cmd:
                cleaned = re.sub(r"%[fFuUdDnNickvm]", "", exec_cmd).strip()
                argv = shlex.split(cleaned)
                if argv:
                    if parsed["terminal"]:
                        argv = ["kitty", "-e"] + argv
                    cwd = parsed["pathField"] if parsed["pathField"] and Path(parsed["pathField"]).is_dir() else str(HOME)
                    subprocess.Popen(argv, cwd=cwd, start_new_session=True,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    return
    subprocess.Popen(["xdg-open", str(p)], start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def unique_target(desktop_dir: Path, base: str, ext: str = "") -> Path:
    cand = desktop_dir / f"{base}{ext}"
    idx = 2
    while cand.exists():
        cand = desktop_dir / f"{base} {idx}{ext}"
        idx += 1
    return cand


def cmd_new_folder(base: str, col: int, row: int):
    desktop_dir = get_desktop_dir()
    dst = unique_target(desktop_dir, base or "新しいフォルダ")
    dst.mkdir(parents=True, exist_ok=True)
    if col >= 0 and row >= 0:
        cmd_save_pos(dst.name, col, row)
    print(json.dumps({"name": dst.name, "path": str(dst)}, ensure_ascii=False))


def cmd_new_file(base: str, col: int, row: int):
    desktop_dir = get_desktop_dir()
    dst = unique_target(desktop_dir, base or "新しいテキスト", ".txt")
    dst.write_text("", encoding="utf-8")
    if col >= 0 and row >= 0:
        cmd_save_pos(dst.name, col, row)
    print(json.dumps({"name": dst.name, "path": str(dst)}, ensure_ascii=False))


def cmd_rename(path_str: str, new_name: str):
    src = Path(path_str)
    clean = new_name.strip().replace("/", "")
    if not src.exists() or not clean or clean in (".", ".."):
        return
    dst = src.parent / clean
    if dst.exists():
        return
    old_name = src.name
    src.rename(dst)
    layout = load_layout()
    if old_name in layout:
        layout[dst.name] = layout.pop(old_name)
        save_layout(layout)


def cmd_trash(path_str: str):
    p = Path(path_str)
    if not p.exists():
        return
    if shutil.which("gio"):
        res = subprocess.run(["gio", "trash", str(p)], capture_output=True)
        if res.returncode == 0:
            return
    trash_files = HOME / ".local/share/Trash/files"
    trash_files.mkdir(parents=True, exist_ok=True)
    dst = unique_target(trash_files, p.stem, p.suffix)
    shutil.move(str(p), str(dst))


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(2)
    action = args[0]
    if action == "list":
        rows = int(args[2]) if len(args) >= 3 and args[1] == "--rows" else 8
        cmd_list(rows)
    elif action == "save-pos" and len(args) >= 4:
        cmd_save_pos(args[1], int(args[2]), int(args[3]))
    elif action == "sort" and len(args) >= 2:
        rows = int(args[3]) if len(args) >= 4 and args[2] == "--rows" else 8
        cmd_sort(args[1], rows)
    elif action == "open" and len(args) >= 2:
        cmd_open(args[1])
    elif action == "new-folder":
        base = args[1] if len(args) >= 2 else "新しいフォルダ"
        col = int(args[2]) if len(args) >= 3 else -1
        row = int(args[3]) if len(args) >= 4 else -1
        cmd_new_folder(base, col, row)
    elif action == "new-file":
        base = args[1] if len(args) >= 2 else "新しいテキスト"
        col = int(args[2]) if len(args) >= 3 else -1
        row = int(args[3]) if len(args) >= 4 else -1
        cmd_new_file(base, col, row)
    elif action == "rename" and len(args) >= 3:
        cmd_rename(args[1], args[2])
    elif action == "trash" and len(args) >= 2:
        cmd_trash(args[1])
    else:
        print("Unknown action", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
