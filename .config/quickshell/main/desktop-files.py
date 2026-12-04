#!/usr/bin/env python3
"""Backend helper for HaDE Desktop Files (~/Desktop) with Windows-style layout."""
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
CODE_EXTS = {
    ".py", ".js", ".ts", ".qml", ".c", ".cpp", ".h", ".rs", ".go",
    ".lua", ".sh", ".json", ".toml", ".yaml", ".yml", ".css", ".html",
}


def get_desktop_dir() -> Path:
    user_dirs = HOME / ".config/user-dirs.dirs"
    if user_dirs.is_file():
        try:
            for line in user_dirs.read_text(encoding="utf-8").splitlines():
                m = re.match(r'^XDG_DESKTOP_DIR="(.+)"$', line.strip())
                if m:
                    p = Path(m.group(1).replace("$HOME", str(HOME)))
                    if p.exists():
                        return p
        except OSError:
            pass
    d = HOME / "Desktop"
    d.mkdir(parents=True, exist_ok=True)
    return d


def load_state() -> dict:
    default = {"autoArrange": False, "alignToGrid": True, "order": [], "positions": {}}
    if not LAYOUT_FILE.is_file():
        return default
    try:
        raw = json.loads(LAYOUT_FILE.read_text(encoding="utf-8"))
        if not isinstance(raw, dict):
            return default
        # Migrate legacy flat {name: [col, row]} format
        if "positions" not in raw:
            pos = {}
            for k, v in raw.items():
                if isinstance(v, list) and len(v) == 2:
                    pos[k] = {"col": max(0, int(v[0])), "row": max(0, int(v[1]))}
            default["positions"] = pos
            return default
        return {
            "autoArrange": bool(raw.get("autoArrange", False)),
            "alignToGrid": bool(raw.get("alignToGrid", True)),
            "order": list(raw.get("order", [])) if isinstance(raw.get("order"), list) else [],
            "positions": dict(raw.get("positions", {})) if isinstance(raw.get("positions"), dict) else {},
        }
    except (OSError, ValueError):
        return default


def save_state(state: dict):
    LAYOUT_FILE.parent.mkdir(parents=True, exist_ok=True)
    LAYOUT_FILE.write_text(json.dumps(state, ensure_ascii=False, indent=2), encoding="utf-8")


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
        try:
            mtime = entry.stat().st_mtime
        except OSError:
            mtime = 0.0
        items.append({
            "name": name,
            "path": str(entry),
            "displayName": display_name,
            "icon": icon,
            "isDir": is_dir,
            "isDesktop": is_desktop,
            "isImage": is_image,
            "mtime": mtime,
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


def nearest_free_slot(target_col: int, target_row: int, occupied: set[tuple[int, int]],
                      max_cols: int, max_rows: int) -> tuple[int, int]:
    cols = max(1, max_cols)
    rows = max(1, max_rows)
    tc = max(0, min(cols - 1, target_col))
    tr = max(0, min(rows - 1, target_row))
    if (tc, tr) not in occupied:
        return tc, tr
    best = None
    best_dist = 10**9
    for c in range(cols):
        for r in range(rows):
            if (c, r) in occupied:
                continue
            # Prefer vertical neighbor in same column like Windows, then closest Manhattan distance
            d = (c - tc) ** 2 + (r - tr) ** 2
            if d < best_dist:
                best_dist = d
                best = (c, r)
    return best if best is not None else next_free_slot(occupied, rows)


def parse_grid_flags(args: list[str]) -> tuple[int, int, int, int, int, int]:
    max_rows, max_cols = 9, 18
    cell_w, cell_h, pad_x, pad_y = 96, 102, 16, 16
    i = 0
    while i < len(args):
        if args[i] == "--rows" and i + 1 < len(args):
            max_rows = max(1, int(args[i + 1])); i += 2
        elif args[i] == "--cols" and i + 1 < len(args):
            max_cols = max(1, int(args[i + 1])); i += 2
        elif args[i] == "--cell-w" and i + 1 < len(args):
            cell_w = max(48, int(args[i + 1])); i += 2
        elif args[i] == "--cell-h" and i + 1 < len(args):
            cell_h = max(48, int(args[i + 1])); i += 2
        elif args[i] == "--pad-x" and i + 1 < len(args):
            pad_x = int(args[i + 1]); i += 2
        elif args[i] == "--pad-y" and i + 1 < len(args):
            pad_y = int(args[i + 1]); i += 2
        else:
            i += 1
    return max_rows, max_cols, cell_w, cell_h, pad_x, pad_y


def cmd_list(args: list[str]):
    max_rows, max_cols, cell_w, cell_h, pad_x, pad_y = parse_grid_flags(args)
    desktop_dir = get_desktop_dir()
    items = scan_entries(desktop_dir)
    state = load_state()
    valid_names = {it["name"] for it in items}
    positions = {k: v for k, v in state["positions"].items() if k in valid_names and isinstance(v, dict)}
    order = [n for n in state["order"] if n in valid_names]
    for it in items:
        if it["name"] not in order:
            order.append(it["name"])

    changed = (positions != state["positions"]) or (order != state["order"])

    if state["autoArrange"]:
        by_name = {it["name"]: it for it in items}
        ordered_items = [by_name[n] for n in order if n in by_name]
        for idx, it in enumerate(ordered_items):
            c = idx // max_rows
            r = idx % max_rows
            px = pad_x + c * cell_w
            py = pad_y + r * cell_h
            it["col"], it["row"], it["px"], it["py"] = c, r, px, py
            new_p = {"col": c, "row": r, "px": px, "py": py}
            if positions.get(it["name"]) != new_p:
                positions[it["name"]] = new_p
                changed = True
        items = ordered_items
    else:
        occupied: set[tuple[int, int]] = set()
        for it in items:
            p = positions.get(it["name"])
            if p is not None and "col" in p and "row" in p:
                c = max(0, min(max_cols - 1, int(p["col"])))
                r = max(0, min(max_rows - 1, int(p["row"])))
                if not state["alignToGrid"] and "px" in p and "py" in p:
                    it["col"], it["row"] = c, r
                    it["px"], it["py"] = float(p["px"]), float(p["py"])
                    occupied.add((c, r))
                    continue
                if (c, r) not in occupied:
                    occupied.add((c, r))
                    px = pad_x + c * cell_w
                    py = pad_y + r * cell_h
                    it["col"], it["row"], it["px"], it["py"] = c, r, px, py
                    continue
            c, r = next_free_slot(occupied, max_rows)
            occupied.add((c, r))
            px = pad_x + c * cell_w
            py = pad_y + r * cell_h
            it["col"], it["row"], it["px"], it["py"] = c, r, px, py
            positions[it["name"]] = {"col": c, "row": r, "px": px, "py": py}
            changed = True

    if changed:
        state["positions"] = positions
        state["order"] = order
        save_state(state)

    for it in items:
        it.pop("mtime", None)

    print(json.dumps({
        "desktopDir": str(desktop_dir),
        "autoArrange": state["autoArrange"],
        "alignToGrid": state["alignToGrid"],
        "items": items,
    }, ensure_ascii=False))


def cmd_save_positions(payload_json: str, args: list[str]):
    max_rows, max_cols, cell_w, cell_h, pad_x, pad_y = parse_grid_flags(args)
    updates = json.loads(payload_json)
    if not isinstance(updates, list):
        return
    state = load_state()
    positions = state["positions"]

    if state["autoArrange"]:
        # Reorder moved items to target linear index
        order = list(state["order"])
        moved_names = [u["name"] for u in updates if "name" in u]
        for n in moved_names:
            if n in order:
                order.remove(n)
        first = updates[0] if updates else {}
        target_idx = max(0, int(first.get("col", 0)) * max_rows + int(first.get("row", 0)))
        target_idx = min(len(order), target_idx)
        for offset, n in enumerate(moved_names):
            order.insert(target_idx + offset, n)
        state["order"] = order
        for idx, n in enumerate(order):
            c = idx // max_rows
            r = idx % max_rows
            positions[n] = {"col": c, "row": r, "px": pad_x + c * cell_w, "py": pad_y + r * cell_h}
        save_state(state)
        return

    moving_set = {u["name"] for u in updates if "name" in u}
    occupied: set[tuple[int, int]] = set()
    for name, p in positions.items():
        if name not in moving_set and isinstance(p, dict) and "col" in p and "row" in p:
            occupied.add((int(p["col"]), int(p["row"])))

    for u in updates:
        name = u.get("name")
        if not name:
            continue
        tc = max(0, min(max_cols - 1, int(u.get("col", 0))))
        tr = max(0, min(max_rows - 1, int(u.get("row", 0))))
        if state["alignToGrid"]:
            c, r = nearest_free_slot(tc, tr, occupied, max_cols, max_rows)
            occupied.add((c, r))
            positions[name] = {"col": c, "row": r, "px": pad_x + c * cell_w, "py": pad_y + r * cell_h}
        else:
            px = max(0.0, float(u.get("px", pad_x + tc * cell_w)))
            py = max(0.0, float(u.get("py", pad_y + tr * cell_h)))
            positions[name] = {"col": tc, "row": tr, "px": px, "py": py}

    state["positions"] = positions
    save_state(state)


def cmd_set_option(key: str, val: str, args: list[str]):
    state = load_state()
    if key in ("autoArrange", "alignToGrid"):
        state[key] = val.lower() in ("1", "true", "yes", "on")
        if state["autoArrange"]:
            state["alignToGrid"] = True
        save_state(state)
    cmd_list(args)


def cmd_sort(mode: str, args: list[str]):
    max_rows, _, cell_w, cell_h, pad_x, pad_y = parse_grid_flags(args)
    desktop_dir = get_desktop_dir()
    items = scan_entries(desktop_dir)
    if mode == "type":
        items.sort(key=lambda it: (
            0 if it["isDir"] else (1 if it["isDesktop"] else 2),
            Path(it["name"]).suffix.lower(),
            it["displayName"].lower(),
        ))
    elif mode == "mtime":
        items.sort(key=lambda it: (-it["mtime"], it["displayName"].lower()))
    else:
        items.sort(key=lambda it: (not it["isDir"], it["displayName"].lower()))

    state = load_state()
    state["order"] = [it["name"] for it in items]
    positions = {}
    for idx, it in enumerate(items):
        c = idx // max_rows
        r = idx % max_rows
        positions[it["name"]] = {"col": c, "row": r, "px": pad_x + c * cell_w, "py": pad_y + r * cell_h}
    state["positions"] = positions
    save_state(state)
    cmd_list(args)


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


def unique_target(folder: Path, base: str, ext: str = "") -> Path:
    cand = folder / f"{base}{ext}"
    idx = 2
    while cand.exists():
        cand = folder / f"{base} {idx}{ext}"
        idx += 1
    return cand


def cmd_move_into(folder_str: str, paths: list[str]):
    folder = Path(folder_str)
    if not folder.is_dir():
        return
    state = load_state()
    for p_str in paths:
        src = Path(p_str)
        if not src.exists() or src.resolve() == folder.resolve():
            continue
        dst = folder / src.name
        if dst.exists():
            dst = unique_target(folder, src.stem, src.suffix)
        shutil.move(str(src), str(dst))
        state["positions"].pop(src.name, None)
        if src.name in state["order"]:
            state["order"].remove(src.name)
    save_state(state)


def cmd_new_folder(base: str, col: int, row: int, args: list[str]):
    max_rows, max_cols, cell_w, cell_h, pad_x, pad_y = parse_grid_flags(args)
    desktop_dir = get_desktop_dir()
    dst = unique_target(desktop_dir, base or "新しいフォルダ")
    dst.mkdir(parents=True, exist_ok=True)
    if col >= 0 and row >= 0:
        cmd_save_positions(json.dumps([{"name": dst.name, "col": col, "row": row}]),
                           ["--rows", str(max_rows), "--cols", str(max_cols),
                            "--cell-w", str(cell_w), "--cell-h", str(cell_h),
                            "--pad-x", str(pad_x), "--pad-y", str(pad_y)])


def cmd_new_file(base: str, col: int, row: int, args: list[str]):
    max_rows, max_cols, cell_w, cell_h, pad_x, pad_y = parse_grid_flags(args)
    desktop_dir = get_desktop_dir()
    dst = unique_target(desktop_dir, base or "新しいテキスト", ".txt")
    dst.write_text("", encoding="utf-8")
    if col >= 0 and row >= 0:
        cmd_save_positions(json.dumps([{"name": dst.name, "col": col, "row": row}]),
                           ["--rows", str(max_rows), "--cols", str(max_cols),
                            "--cell-w", str(cell_w), "--cell-h", str(cell_h),
                            "--pad-x", str(pad_x), "--pad-y", str(pad_y)])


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
    state = load_state()
    if old_name in state["positions"]:
        state["positions"][dst.name] = state["positions"].pop(old_name)
    state["order"] = [dst.name if n == old_name else n for n in state["order"]]
    save_state(state)


def cmd_trash(paths: list[str]):
    state = load_state()
    for path_str in paths:
        p = Path(path_str)
        if not p.exists():
            continue
        trashed = False
        if shutil.which("gio"):
            res = subprocess.run(["gio", "trash", str(p)], capture_output=True)
            trashed = res.returncode == 0
        if not trashed:
            trash_files = HOME / ".local/share/Trash/files"
            trash_files.mkdir(parents=True, exist_ok=True)
            dst = unique_target(trash_files, p.stem, p.suffix)
            shutil.move(str(p), str(dst))
        state["positions"].pop(p.name, None)
        if p.name in state["order"]:
            state["order"].remove(p.name)
    save_state(state)


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(2)
    action = args[0]
    if action == "list":
        cmd_list(args[1:])
    elif action == "save-positions" and len(args) >= 2:
        cmd_save_positions(args[1], args[2:])
    elif action == "set-option" and len(args) >= 3:
        cmd_set_option(args[1], args[2], args[3:])
    elif action == "sort" and len(args) >= 2:
        cmd_sort(args[1], args[2:])
    elif action == "open" and len(args) >= 2:
        cmd_open(args[1])
    elif action == "move-into" and len(args) >= 3:
        cmd_move_into(args[1], args[2:])
    elif action == "new-folder":
        base = args[1] if len(args) >= 2 else "新しいフォルダ"
        col = int(args[2]) if len(args) >= 3 else -1
        row = int(args[3]) if len(args) >= 4 else -1
        cmd_new_folder(base, col, row, args[4:])
    elif action == "new-file":
        base = args[1] if len(args) >= 2 else "新しいテキスト"
        col = int(args[2]) if len(args) >= 3 else -1
        row = int(args[3]) if len(args) >= 4 else -1
        cmd_new_file(base, col, row, args[4:])
    elif action == "rename" and len(args) >= 3:
        cmd_rename(args[1], args[2])
    elif action == "trash" and len(args) >= 2:
        cmd_trash(args[1:])
    else:
        print("Unknown action", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
