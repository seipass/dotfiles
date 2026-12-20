#!/usr/bin/env python3
"""
we-helper.py - Fast Wallpaper Engine & local media scanner/resolver for Quickshell + hade-we-engine.
Zero disk PKG unpacking: scene.pkg is mounted directly in memory by hade-we-engine.
"""

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote, unquote, urlparse

HOME = Path.home()
THUMB_CACHE = HOME / ".cache" / "quickshell" / "we-thumbs"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif"}
VIDEO_EXTS = {".mp4", ".webm", ".mkv", ".mov", ".m4v", ".avi"}
WEB_EXTS = {".html", ".htm"}


def to_file_uri(p: Path) -> str:
    return "file://" + quote(str(p.resolve()), safe="/:@-._~!$&'()*+,;=")


def from_uri(raw: str) -> Path:
    s = (raw or "").strip()
    if s.startswith("file://"):
        return Path(unquote(urlparse(s).path))
    return Path(os.path.expanduser(s))


def safe_load_json(path: Path):
    if not path.is_file():
        return None
    try:
        raw = path.read_text(encoding="utf-8", errors="replace").lstrip("\ufeff")
        raw = re.sub(r",\s*([}\]])", r"\1", raw)
        return json.loads(raw)
    except Exception:
        return None


def find_steam_workshop_dirs() -> list[Path]:
    candidates = set()
    for vdf in (
        HOME / ".local/share/Steam/steamapps/libraryfolders.vdf",
        HOME / ".steam/steam/steamapps/libraryfolders.vdf",
        HOME / ".var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/libraryfolders.vdf",
    ):
        if not vdf.is_file():
            continue
        try:
            txt = vdf.read_text(encoding="utf-8", errors="replace")
            for m in re.finditer(r'"path"\s+"([^"]+)"', txt):
                lib = Path(m.group(1).replace("\\\\", "/"))
                candidates.add(lib / "steamapps/workshop/content/431960")
                candidates.add(lib / "steamapps/common/wallpaper_engine/projects/defaultprojects")
        except Exception:
            pass
    for fb in (
        HOME / ".local/share/Steam/steamapps/workshop/content/431960",
        HOME / ".steam/steam/steamapps/workshop/content/431960",
        HOME / "Pictures/WallpaperEngine",
        HOME / ".local/share/wallpaperengine",
    ):
        candidates.add(fb)
    return sorted([p for p in candidates if p.is_dir()], key=lambda x: str(x))


def extract_video_thumb(video_path: Path) -> Path | None:
    THUMB_CACHE.mkdir(parents=True, exist_ok=True)
    try:
        st = video_path.stat()
        key = hashlib.sha1(f"{video_path}:{st.st_mtime_ns}:{st.st_size}".encode()).hexdigest()[:16]
    except OSError:
        key = hashlib.sha1(str(video_path).encode()).hexdigest()[:16]
    out = THUMB_CACHE / f"{key}.jpg"
    if out.is_file() and out.stat().st_size > 0:
        return out
    for extra in (["-ss", "00:00:01"], []):
        try:
            subprocess.run(
                [
                    "ffmpeg", "-y", "-loglevel", "error",
                    *extra, "-i", str(video_path),
                    "-frames:v", "1", "-vf", "scale='min(480,iw)':-2", "-q:v", "4", str(out),
                ],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10, check=False,
            )
            if out.is_file() and out.stat().st_size > 0:
                return out
        except Exception:
            pass
    return None


def resolve_preview(wp_dir: Path, project: dict | None) -> str:
    if project and project.get("preview"):
        cand = wp_dir / str(project["preview"])
        if cand.is_file():
            return to_file_uri(cand)
    for name in ("preview.jpg", "preview.png", "preview.jpeg", "preview.webp", "preview.gif"):
        cand = wp_dir / name
        if cand.is_file():
            return to_file_uri(cand)
    return ""


def scan_wallpapers():
    workshop_items = []
    seen_dirs = set()
    roots = find_steam_workshop_dirs()

    for root in roots:
        try:
            entries = sorted(root.iterdir(), key=lambda p: p.name.lower())
        except OSError:
            continue
        for sub in entries:
            if not sub.is_dir():
                continue
            rp = str(sub.resolve())
            if rp in seen_dirs:
                continue
            proj_path = sub / "project.json"
            if not proj_path.is_file():
                continue
            proj = safe_load_json(proj_path)
            if not isinstance(proj, dict):
                continue
            seen_dirs.add(rp)

            wtype = str(proj.get("type", "")).strip().lower()
            target = str(proj.get("file", "")).lower()
            if wtype not in ("scene", "video", "web"):
                if any(target.endswith(ext) for ext in VIDEO_EXTS):
                    wtype = "video"
                elif any(target.endswith(ext) for ext in WEB_EXTS):
                    wtype = "web"
                elif target.endswith(".json") or target.endswith(".pkg") or (sub / "scene.pkg").is_file():
                    wtype = "scene"
                else:
                    continue

            preview = resolve_preview(sub, proj)
            if not preview and wtype == "video" and proj.get("file"):
                vfile = sub / str(proj["file"])
                if vfile.is_file():
                    th = extract_video_thumb(vfile)
                    if th:
                        preview = to_file_uri(th)

            workshop_items.append({
                "id": sub.name,
                "title": str(proj.get("title") or sub.name),
                "type": wtype,
                "path": to_file_uri(proj_path),
                "dir": rp,
                "preview": preview,
                "file": str(proj.get("file", "")),
                "tags": proj.get("tags") if isinstance(proj.get("tags"), list) else [],
            })

    local_media = []
    seen_files = set()
    for folder in (HOME / "Pictures", HOME / "Videos"):
        if not folder.is_dir():
            continue
        try:
            children = sorted(folder.iterdir(), key=lambda p: p.name.lower())
        except OSError:
            continue
        for f in children:
            if not f.is_file():
                continue
            ext = f.suffix.lower()
            if ext not in IMAGE_EXTS and ext not in VIDEO_EXTS:
                continue
            rf = str(f.resolve())
            if rf in seen_files:
                continue
            seen_files.add(rf)
            kind = "video" if ext in VIDEO_EXTS else "image"
            preview = to_file_uri(f)
            if kind == "video":
                th = extract_video_thumb(f)
                preview = to_file_uri(th) if th else ""
            local_media.append({
                "name": f.name,
                "kind": kind,
                "path": to_file_uri(f),
                "preview": preview,
                "folder": folder.name,
            })

    return {
        "workshop": workshop_items,
        "localMedia": local_media,
        "workshopDirs": [str(r) for r in roots],
    }


def prepare_wallpaper(raw_target: str) -> dict:
    if not raw_target or not raw_target.strip():
        return {"kind": "none", "source": "", "preview": "", "title": "", "project": ""}

    p = from_uri(raw_target)
    if not p.exists():
        return {"kind": "image", "source": raw_target, "preview": raw_target, "title": p.name, "project": ""}

    if p.is_dir() and (p / "project.json").is_file():
        p = p / "project.json"

    if p.is_file() and p.name.lower() == "project.json":
        wp_dir = p.parent
        proj = safe_load_json(p) or {}
        title = str(proj.get("title") or wp_dir.name)
        wtype = str(proj.get("type", "")).strip().lower()
        rel_file = str(proj.get("file", "")).strip()
        target_file = (wp_dir / rel_file) if rel_file else None
        preview = resolve_preview(wp_dir, proj)

        if not wtype:
            if target_file and target_file.suffix.lower() in VIDEO_EXTS:
                wtype = "video"
            elif target_file and target_file.suffix.lower() in WEB_EXTS:
                wtype = "web"
            else:
                wtype = "scene"

        if wtype == "video":
            if not target_file or not target_file.is_file():
                for cand in wp_dir.iterdir():
                    if cand.is_file() and cand.suffix.lower() in VIDEO_EXTS:
                        target_file = cand
                        break
            if target_file and target_file.is_file():
                if not preview:
                    th = extract_video_thumb(target_file)
                    if th:
                        preview = to_file_uri(th)
                return {
                    "kind": "video",
                    "source": str(target_file.resolve()),
                    "preview": preview,
                    "title": title,
                    "project": str(p.resolve()),
                }

        if wtype == "web":
            if not target_file or not target_file.is_file():
                for name in ("index.html", "index.htm"):
                    if (wp_dir / name).is_file():
                        target_file = wp_dir / name
                        break
            if target_file and target_file.is_file():
                return {
                    "kind": "web",
                    "source": to_file_uri(target_file),
                    "preview": preview,
                    "title": title,
                    "project": str(p.resolve()),
                }

        # Scene -> hand project.json directly to native hade-we-engine!
        return {
            "kind": "scene",
            "source": str(p.resolve()),
            "preview": preview,
            "title": title,
            "project": str(p.resolve()),
        }

    if p.is_file() and p.suffix.lower() == ".pkg":
        return {
            "kind": "scene",
            "source": str(p.resolve()),
            "preview": resolve_preview(p.parent, None),
            "title": p.stem,
            "project": "",
        }

    ext = p.suffix.lower()
    if ext in VIDEO_EXTS:
        th = extract_video_thumb(p)
        return {
            "kind": "video",
            "source": str(p.resolve()),
            "preview": to_file_uri(th) if th else "",
            "title": p.stem,
            "project": "",
        }

    if ext in WEB_EXTS:
        proj = p.parent / "project.json"
        return {
            "kind": "web",
            "source": to_file_uri(p),
            "preview": resolve_preview(p.parent, None),
            "title": p.stem,
            "project": str(proj.resolve()) if proj.is_file() else "",
        }

    uri = to_file_uri(p)
    return {"kind": "image", "source": uri, "preview": uri, "title": p.name, "project": ""}


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "Usage: we-helper.py [list|prepare <uri>]"}))
        sys.exit(2)
    cmd = sys.argv[1]
    if cmd == "list":
        print(json.dumps(scan_wallpapers(), ensure_ascii=False))
    elif cmd == "prepare":
        target = sys.argv[2] if len(sys.argv) > 2 else ""
        print(json.dumps(prepare_wallpaper(target), ensure_ascii=False))
    else:
        print(json.dumps({"error": f"Unknown command: {cmd}"}))
        sys.exit(2)


if __name__ == "__main__":
    main()
