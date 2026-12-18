#!/usr/bin/env python3
"""Lightweight Obsidian-compatible Markdown note vault backend for HaDE Quick Tools.

Zero external dependencies (Python 3 stdlib only).
Stores real .md files in ~/.local/share/hade-notes/ (or HADE_NOTES_DIR).
"""

import configparser
import datetime
import json
import os
import re
import shutil
import sys
from pathlib import Path

VAULT_DIR = Path(os.environ.get("HADE_NOTES_DIR") or (Path.home() / ".local/share/hade-notes"))
TRASH_DIR = VAULT_DIR / ".trash"
META_FILE = VAULT_DIR / "_meta.json"
DAILY_INI = Path.home() / ".config/quickshell/main/daily-tools.ini"

FENCE_RE = re.compile(r"```.*?```", re.S)
INLINE_CODE_RE = re.compile(r"`[^`\n]+`")
TAG_RE = re.compile(r"(?:^|[\s,(（\[【])#([^\s#.,;:!?()\[\]{}「」『』、。]+)")
WIKILINK_RE = re.compile(r"\[\[([^\]|#]+?)(?:#[^\]|]+)?(?:\|[^\]]+)?\]\]")
TASK_RE = re.compile(r"^(\s*[-*]\s+)\[([ xX])\](\s*.*)$")
INVALID_FN_RE = re.compile(r'[\\/:*?"<>|\x00-\x1f]+')


def ensure_vault() -> dict:
    VAULT_DIR.mkdir(parents=True, exist_ok=True)
    meta = {"pinned": [], "migrated": False}
    if META_FILE.exists():
        try:
            loaded = json.loads(META_FILE.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                meta["pinned"] = [str(x) for x in loaded.get("pinned", []) if isinstance(x, str)]
                meta["migrated"] = bool(loaded.get("migrated", False))
        except Exception:
            pass

    if not meta["migrated"]:
        md_files = list(VAULT_DIR.glob("*.md"))
        if not md_files and DAILY_INI.exists():
            try:
                cp = configparser.RawConfigParser()
                cp.read(DAILY_INI, encoding="utf-8")
                legacy = cp.get("DailyTools", "notes", fallback="").strip()
                if legacy:
                    # Qt Settings may store escaped newlines or surrounding quotes
                    if len(legacy) >= 2 and legacy[0] == '"' and legacy[-1] == '"':
                        try:
                            legacy = json.loads(legacy)
                        except Exception:
                            legacy = legacy[1:-1]
                    legacy = legacy.replace("\\n", "\n")
                    (VAULT_DIR / "Quick Note.md").write_text(legacy + "\n", encoding="utf-8")
                    meta["pinned"].append("Quick Note.md")
            except Exception:
                pass
        meta["migrated"] = True
        save_meta(meta)

    if not list(VAULT_DIR.glob("*.md")):
        (VAULT_DIR / "Quick Note.md").write_text(
            "# Quick Note\n\nメモを自由に書けます。`[[ノート名]]` でリンク、`#タグ` で整理、`- [ ]` でチェックリストが使えます。\n",
            encoding="utf-8",
        )
    return meta


def save_meta(meta: dict) -> None:
    tmp = META_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(META_FILE)


def safe_filename(raw: str) -> str:
    base = Path(raw).name
    if not base.endswith(".md"):
        base += ".md"
    stem = INVALID_FN_RE.sub(" ", base[:-3]).strip().strip(".")
    if not stem:
        stem = "Untitled"
    return stem[:80] + ".md"


def resolve_note(filename: str) -> Path:
    name = Path(filename).name
    if not name.endswith(".md") or name.startswith(".") or "/" in filename or "\\" in filename:
        raise ValueError("Invalid filename")
    return VAULT_DIR / name


def format_mtime(ts: float) -> str:
    dt = datetime.datetime.fromtimestamp(ts)
    now = datetime.datetime.now()
    if dt.date() == now.date():
        return dt.strftime("%H:%M")
    if dt.year == now.year:
        return dt.strftime("%m/%d")
    return dt.strftime("%Y/%m/%d")


def parse_note_meta(path: Path, pinned_set: set[str]) -> tuple[dict, list[str]]:
    try:
        content = path.read_text(encoding="utf-8", errors="replace")
    except Exception:
        content = ""
    st = path.stat()
    stripped_code = INLINE_CODE_RE.sub(" ", FENCE_RE.sub(" ", content))

    tags = []
    seen_tags = set()
    for line in stripped_code.splitlines():
        if line.lstrip().startswith("#") and (len(line.lstrip()) == 1 or line.lstrip()[1] in "# "):
            # Skip markdown heading hashes at start of line, still parse inline tags after first space
            parts = line.lstrip().lstrip("#")
            scan = parts
        else:
            scan = line
        for m in TAG_RE.finditer(scan):
            t = m.group(1).strip()
            low = t.lower()
            if t and not t.isdigit() and low not in seen_tags:
                seen_tags.add(low)
                tags.append(t)

    links = []
    seen_links = set()
    for m in WIKILINK_RE.finditer(stripped_code):
        target = m.group(1).strip()
        low = target.lower()
        if target and low not in seen_links:
            seen_links.add(low)
            links.append(target)

    todo_done = 0
    todo_total = 0
    excerpt = ""
    for line in content.splitlines():
        tm = TASK_RE.match(line)
        if tm:
            todo_total += 1
            if tm.group(2).lower() == "x":
                todo_done += 1
        s = line.strip()
        if not excerpt and s and not s.startswith("#") and not s.startswith("```") and s != "---":
            clean = re.sub(r"^[-*]\s+\[[ xX]\]\s*", "", s)
            clean = re.sub(r"^[-*>]\s+", "", clean)
            excerpt = clean[:110]

    words = len(re.findall(r"\S+", content))
    stem = path.stem
    info = {
        "filename": path.name,
        "name": stem,
        "excerpt": excerpt,
        "tags": tags,
        "links": links,
        "backlinks": [],
        "pinned": path.name in pinned_set,
        "mtime": st.st_mtime,
        "mtimeLabel": format_mtime(st.st_mtime),
        "wordCount": words,
        "charCount": len(content),
        "todoDone": todo_done,
        "todoTotal": todo_total,
    }
    return info, links


def build_index(meta: dict) -> dict:
    pinned_set = set(meta.get("pinned", []))
    notes = []
    link_map: dict[str, list[str]] = {}
    all_tags_count: dict[str, int] = {}

    for p in VAULT_DIR.glob("*.md"):
        if p.name.startswith(".") or p.name.startswith("_"):
            continue
        info, links = parse_note_meta(p, pinned_set)
        notes.append(info)
        for target in links:
            key = target.lower()
            link_map.setdefault(key, []).append(info["filename"])
        for t in info["tags"]:
            all_tags_count[t] = all_tags_count.get(t, 0) + 1

    fn_to_name = {n["filename"]: n["name"] for n in notes}
    for n in notes:
        bl_files = link_map.get(n["name"].lower(), [])
        n["backlinks"] = [
            {"filename": f, "name": fn_to_name[f]}
            for f in sorted(set(bl_files))
            if f != n["filename"] and f in fn_to_name
        ]

    notes.sort(key=lambda n: (0 if n["pinned"] else 1, -n["mtime"], n["name"].lower()))
    tags_sorted = [
        {"tag": t, "count": c}
        for t, c in sorted(all_tags_count.items(), key=lambda kv: (-kv[1], kv[0].lower()))
    ]
    return {"vaultDir": str(VAULT_DIR), "notes": notes, "tags": tags_sorted}


def unique_path(desired_filename: str) -> Path:
    base = desired_filename[:-3] if desired_filename.endswith(".md") else desired_filename
    candidate = VAULT_DIR / (base + ".md")
    idx = 2
    while candidate.exists():
        candidate = VAULT_DIR / f"{base} {idx}.md"
        idx += 1
    return candidate


def main() -> int:
    meta = ensure_vault()
    args = sys.argv[1:]
    cmd = args[0] if args else "list"

    if cmd == "list":
        print(json.dumps(build_index(meta), ensure_ascii=False))
        return 0

    if cmd == "read" and len(args) >= 2:
        p = resolve_note(args[1])
        if not p.exists():
            print(json.dumps({"error": "not_found"}, ensure_ascii=False))
            return 1
        content = p.read_text(encoding="utf-8", errors="replace")
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == p.name), None)
        print(json.dumps({"filename": p.name, "name": p.stem, "content": content, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "save" and len(args) >= 2:
        p = resolve_note(args[1])
        if len(args) >= 4 and args[2] == "--b64":
            import base64
            content = base64.b64decode(args[3]).decode("utf-8", errors="replace")
        else:
            content = sys.stdin.read()
        tmp = p.with_suffix(".md.tmp")
        tmp.write_text(content, encoding="utf-8")
        tmp.replace(p)
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == p.name), None)
        print(json.dumps({"ok": True, "filename": p.name, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "create":
        raw_title = args[1].strip() if len(args) >= 2 and args[1].strip() else datetime.datetime.now().strftime("Note %m-%d %H%M")
        desired = safe_filename(raw_title)
        open_if_exists = len(args) >= 3 and args[2] == "--open-existing"
        target = VAULT_DIR / desired
        if target.exists() and open_if_exists:
            content = target.read_text(encoding="utf-8", errors="replace")
        else:
            target = unique_path(desired)
            content = f"# {target.stem}\n\n"
            target.write_text(content, encoding="utf-8")
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == target.name), None)
        print(json.dumps({"filename": target.name, "name": target.stem, "content": content, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "daily":
        now = datetime.datetime.now()
        weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        fname = now.strftime("%Y-%m-%d") + ".md"
        target = VAULT_DIR / fname
        if not target.exists():
            wd = weekdays[now.weekday()]
            content = f"# {now.strftime('%Y-%m-%d')} ({wd})\n\n#daily\n\n## Tasks\n- [ ] \n\n## Notes\n\n"
            target.write_text(content, encoding="utf-8")
        else:
            content = target.read_text(encoding="utf-8", errors="replace")
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == target.name), None)
        print(json.dumps({"filename": target.name, "name": target.stem, "content": content, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "append-daily":
        import base64
        now = datetime.datetime.now()
        weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        fname = now.strftime("%Y-%m-%d") + ".md"
        target = VAULT_DIR / fname
        if len(args) >= 3 and args[1] == "--b64":
            addition = base64.b64decode(args[2]).decode("utf-8", errors="replace").strip()
        elif len(args) >= 2:
            addition = args[1].strip()
        else:
            addition = sys.stdin.read().strip()
        if not target.exists():
            wd = weekdays[now.weekday()]
            base_txt = f"# {now.strftime('%Y-%m-%d')} ({wd})\n\n#daily\n\n## Tasks\n- [ ] \n\n## Notes\n"
        else:
            base_txt = target.read_text(encoding="utf-8", errors="replace")
        if addition:
            sep = "" if base_txt.endswith("\n") else "\n"
            base_txt = base_txt + sep + addition + "\n"
        tmp = target.with_suffix(".md.tmp")
        tmp.write_text(base_txt, encoding="utf-8")
        tmp.replace(target)
        index = build_index(meta)
        print(json.dumps({"ok": True, "filename": target.name, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "rename" and len(args) >= 3:
        old_p = resolve_note(args[1])
        if not old_p.exists():
            print(json.dumps({"error": "not_found"}, ensure_ascii=False))
            return 1
        new_fn = safe_filename(args[2])
        if new_fn == old_p.name:
            index = build_index(meta)
            print(json.dumps({"filename": old_p.name, "name": old_p.stem, "index": index}, ensure_ascii=False))
            return 0
        new_p = unique_path(new_fn)
        old_stem = old_p.stem
        new_stem = new_p.stem
        old_p.rename(new_p)
        if old_p.name in meta["pinned"]:
            meta["pinned"] = [new_p.name if x == old_p.name else x for x in meta["pinned"]]
            save_meta(meta)
        # Update [[Old Name]] wikilinks across vault (Obsidian-style)
        wl_pat = re.compile(r"\[\[" + re.escape(old_stem) + r"((?:#[^\]|]+)?(?:\|[^\]]+)?)\]\]", re.I)
        for other in VAULT_DIR.glob("*.md"):
            try:
                txt = other.read_text(encoding="utf-8", errors="replace")
                updated, count = wl_pat.subn(lambda m: f"[[{new_stem}{m.group(1)}]]", txt)
                if count > 0:
                    other.write_text(updated, encoding="utf-8")
            except Exception:
                pass
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == new_p.name), None)
        print(json.dumps({"filename": new_p.name, "name": new_stem, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "delete" and len(args) >= 2:
        p = resolve_note(args[1])
        if p.exists():
            TRASH_DIR.mkdir(parents=True, exist_ok=True)
            stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
            shutil.move(str(p), str(TRASH_DIR / f"{p.stem}_{stamp}.md"))
        if p.name in meta["pinned"]:
            meta["pinned"] = [x for x in meta["pinned"] if x != p.name]
            save_meta(meta)
        index = build_index(meta)
        print(json.dumps({"ok": True, "index": index}, ensure_ascii=False))
        return 0

    if cmd == "pin" and len(args) >= 2:
        p = resolve_note(args[1])
        if p.name in meta["pinned"]:
            meta["pinned"] = [x for x in meta["pinned"] if x != p.name]
        else:
            meta["pinned"].append(p.name)
        save_meta(meta)
        index = build_index(meta)
        print(json.dumps({"ok": True, "pinned": p.name in meta["pinned"], "index": index}, ensure_ascii=False))
        return 0

    if cmd == "toggle-task" and len(args) >= 3:
        p = resolve_note(args[1])
        line_idx = int(args[2])
        if not p.exists():
            print(json.dumps({"error": "not_found"}, ensure_ascii=False))
            return 1
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
        if 0 <= line_idx < len(lines):
            raw_line = lines[line_idx]
            ending = "\n" if raw_line.endswith("\n") else ""
            body = raw_line[:-1] if ending else raw_line
            tm = TASK_RE.match(body)
            if tm:
                new_mark = " " if tm.group(2).lower() == "x" else "x"
                lines[line_idx] = f"{tm.group(1)}[{new_mark}]{tm.group(3)}{ending}"
        new_content = "".join(lines)
        tmp = p.with_suffix(".md.tmp")
        tmp.write_text(new_content, encoding="utf-8")
        tmp.replace(p)
        index = build_index(meta)
        note_meta = next((n for n in index["notes"] if n["filename"] == p.name), None)
        print(json.dumps({"filename": p.name, "content": new_content, "meta": note_meta, "index": index}, ensure_ascii=False))
        return 0

    print(json.dumps({"error": "unknown_command"}, ensure_ascii=False))
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
