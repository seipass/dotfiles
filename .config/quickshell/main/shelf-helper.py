#!/usr/bin/env python3
"""Lightweight zero-dependency helper for HaDE Quick Drop Shelf.

Subcommands (all output single-line JSON on stdout):
  probe --items-b64 <b64-json>
      Inspect file existence (broken-link detection), size, directory item count,
      and image pixel dimensions (PNG/JPEG/GIF/BMP/WebP/SVG) using stdlib only.
  fetch-title --id <item-id> --url <http-url>
      Fetch HTML <title> (or og:title) with a short timeout and 64 KiB read cap.
  zip --paths-b64 <b64-json> [--out-dir <dir>]
      Archive selected files/directories into a timestamped ZIP file.
"""

import argparse
import base64
import datetime
import html
import json
import os
import re
import struct
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

TITLE_RE = re.compile(r"<title[^>]*>(.*?)</title>", re.I | re.S)
OG_TITLE_RE = re.compile(
    r'<meta[^>]+(?:property|name)\s*=\s*["\'](?:og:title|twitter:title)["\'][^>]+content\s*=\s*["\']([^"\']+)["\']',
    re.I,
)
OG_TITLE_REV_RE = re.compile(
    r'<meta[^>]+content\s*=\s*["\']([^"\']+)["\'][^>]+(?:property|name)\s*=\s*["\'](?:og:title|twitter:title)["\']',
    re.I,
)
CHARSET_RE = re.compile(r'charset\s*=\s*["\']?([a-zA-Z0-9._-]+)', re.I)
SVG_W_RE = re.compile(r'\bwidth\s*=\s*["\'](\d+(?:\.\d+)?)', re.I)
SVG_H_RE = re.compile(r'\bheight\s*=\s*["\'](\d+(?:\.\d+)?)', re.I)
SVG_VB_RE = re.compile(
    r'\bviewBox\s*=\s*["\']\s*[-+]?\d*\.?\d+[\s,]+[-+]?\d*\.?\d+[\s,]+(\d+(?:\.\d+)?)[\s,]+(\d+(?:\.\d+)?)',
    re.I,
)

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".svg", ".avif"}


def format_size(num_bytes: int) -> str:
    n = max(0, int(num_bytes))
    if n >= 1024 * 1024 * 1024:
        return f"{n / (1024 * 1024 * 1024):.1f} GB"
    if n >= 1024 * 1024:
        return f"{n / (1024 * 1024):.1f} MB"
    if n >= 1024:
        return f"{round(n / 1024)} KB"
    return f"{n} B"


def probe_image_dimensions(path: Path) -> tuple[int, int]:
    ext = path.suffix.lower()
    try:
        with path.open("rb") as f:
            head = f.read(64)
            if len(head) < 10:
                return 0, 0

            # PNG
            if head[:8] == b"\x89PNG\r\n\x1a\n" and len(head) >= 24:
                w, h = struct.unpack(">II", head[16:24])
                return int(w), int(h)

            # GIF
            if head[:6] in (b"GIF87a", b"GIF89a"):
                w, h = struct.unpack("<HH", head[6:10])
                return int(w), int(h)

            # BMP
            if head[:2] == b"BM" and len(head) >= 26:
                w, h = struct.unpack("<ii", head[18:26])
                return abs(int(w)), abs(int(h))

            # WebP (RIFF....WEBP)
            if head[:4] == b"RIFF" and head[8:12] == b"WEBP" and len(head) >= 30:
                chunk = head[12:16]
                if chunk == b"VP8X":
                    w = 1 + int.from_bytes(head[24:27], "little")
                    h = 1 + int.from_bytes(head[27:30], "little")
                    return w, h
                if chunk == b"VP8 " and len(head) >= 30:
                    w, h = struct.unpack("<HH", head[26:30])
                    return w & 0x3FFF, h & 0x3FFF
                if chunk == b"VP8L" and len(head) >= 25:
                    b0, b1, b2, b3 = head[21:25]
                    w = 1 + (((b1 & 0x3F) << 8) | b0)
                    h = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6))
                    return w, h

            # JPEG
            if head[:2] == b"\xff\xd8":
                f.seek(2)
                for _ in range(128):
                    b = f.read(1)
                    if not b:
                        break
                    while b == b"\xff":
                        b = f.read(1)
                        if not b:
                            return 0, 0
                    marker = b[0]
                    if marker in (0xD8, 0xD9, 0x01) or (0xD0 <= marker <= 0xD7):
                        continue
                    seg_len_raw = f.read(2)
                    if len(seg_len_raw) < 2:
                        break
                    seg_len = struct.unpack(">H", seg_len_raw)[0]
                    if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        sof = f.read(5)
                        if len(sof) == 5:
                            h, w = struct.unpack(">HH", sof[1:5])
                            return int(w), int(h)
                        break
                    if seg_len < 2:
                        break
                    f.seek(seg_len - 2, os.SEEK_CUR)

            # SVG
            if ext == ".svg" or b"<svg" in head.lower():
                f.seek(0)
                snippet = f.read(4096).decode("utf-8", errors="ignore")
                wm = SVG_W_RE.search(snippet)
                hm = SVG_H_RE.search(snippet)
                if wm and hm:
                    return int(round(float(wm.group(1)))), int(round(float(hm.group(1))))
                vbm = SVG_VB_RE.search(snippet)
                if vbm:
                    return int(round(float(vbm.group(1)))), int(round(float(vbm.group(2))))
    except Exception:
        return 0, 0
    return 0, 0


def cmd_probe(items_b64: str) -> dict:
    try:
        items = json.loads(base64.b64decode(items_b64).decode("utf-8"))
    except Exception as e:
        return {"ok": False, "error": str(e), "results": []}

    results = []
    for item in items if isinstance(items, list) else []:
        if not isinstance(item, dict):
            continue
        item_id = str(item.get("id") or "")
        raw_path = str(item.get("path") or "")
        kind = str(item.get("kind") or "")
        if not item_id or not raw_path:
            continue
        p = Path(raw_path)
        exists = p.exists()
        if not exists:
            results.append({
                "id": item_id,
                "missing": True,
                "isDir": bool(item.get("isDir", False)),
                "size": 0,
                "sizeText": "",
                "width": 0,
                "height": 0,
                "dimText": "",
            })
            continue

        is_dir = p.is_dir()
        size = 0
        size_text = ""
        w = 0
        h = 0
        dim_text = ""

        if is_dir:
            count = 0
            capped = False
            try:
                with os.scandir(p) as it:
                    for _ in it:
                        count += 1
                        if count >= 200:
                            capped = True
                            break
            except Exception:
                count = 0
            size_text = f"{count}+ items" if capped else f"{count} items"
        else:
            try:
                size = p.stat().st_size
                size_text = format_size(size)
            except Exception:
                size = 0
                size_text = ""

            if kind == "image" or p.suffix.lower() in IMAGE_EXTS:
                w, h = probe_image_dimensions(p)
                if w > 0 and h > 0:
                    dim_text = f"{w}×{h}"

        results.append({
            "id": item_id,
            "missing": False,
            "isDir": is_dir,
            "size": size,
            "sizeText": size_text,
            "width": w,
            "height": h,
            "dimText": dim_text,
        })

    return {"ok": True, "results": results}


def cmd_fetch_title(item_id: str, url: str) -> dict:
    if not url or not re.match(r"^https?://", url, re.I):
        return {"ok": False, "id": item_id, "url": url, "title": ""}
    try:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36",
                "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
                "Accept-Language": "ja,en;q=0.8",
            },
        )
        with urllib.request.urlopen(req, timeout=4.0) as resp:
            ctype = str(resp.headers.get("Content-Type") or "")
            if ctype and not re.search(r"text/html|application/xhtml", ctype, re.I):
                return {"ok": False, "id": item_id, "url": url, "title": ""}
            raw = resp.read(65536)
            charset = "utf-8"
            cm = CHARSET_RE.search(ctype)
            if cm:
                charset = cm.group(1)
            else:
                head_ascii = raw[:2048].decode("ascii", errors="ignore")
                cm2 = CHARSET_RE.search(head_ascii)
                if cm2:
                    charset = cm2.group(1)
            try:
                text = raw.decode(charset, errors="replace")
            except LookupError:
                text = raw.decode("utf-8", errors="replace")

            title = ""
            m = TITLE_RE.search(text)
            if m:
                title = m.group(1)
            else:
                om = OG_TITLE_RE.search(text) or OG_TITLE_REV_RE.search(text)
                if om:
                    title = om.group(1)

            title = html.unescape(re.sub(r"\s+", " ", title)).strip()
            if len(title) > 110:
                title = title[:109] + "…"
            return {"ok": bool(title), "id": item_id, "url": url, "title": title}
    except Exception:
        return {"ok": False, "id": item_id, "url": url, "title": ""}


def unique_arcname(name: str, used: set[str]) -> str:
    if name not in used:
        used.add(name)
        return name
    stem = Path(name).stem
    suffix = Path(name).suffix
    i = 2
    while True:
        cand = f"{stem}_{i}{suffix}"
        if cand not in used:
            used.add(cand)
            return cand
        i += 1


def cmd_zip(paths_b64: str, out_dir: str) -> dict:
    try:
        raw_paths = json.loads(base64.b64decode(paths_b64).decode("utf-8"))
    except Exception as e:
        return {"ok": False, "error": f"Invalid paths: {e}"}

    valid_paths = []
    seen = set()
    for raw in raw_paths if isinstance(raw_paths, list) else []:
        s = str(raw or "").strip()
        if not s or s in seen:
            continue
        p = Path(s)
        if p.exists():
            seen.add(s)
            valid_paths.append(p)

    if not valid_paths:
        return {"ok": False, "error": "ZIP化できる実在ファイルがありません"}

    base_dir = Path(out_dir) if out_dir else (Path.home() / "Downloads")
    if not base_dir.exists() or not base_dir.is_dir():
        base_dir = Path.home()

    stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    if len(valid_paths) == 1:
        stem = re.sub(r"[^\w\-.]+", "_", valid_paths[0].stem).strip("_") or "DropShelf"
        zip_name = f"{stem}_{stamp}.zip"
    else:
        zip_name = f"DropShelf_{len(valid_paths)}items_{stamp}.zip"

    out_path = base_dir / zip_name
    counter = 2
    while out_path.exists():
        out_path = base_dir / f"{Path(zip_name).stem}_{counter}.zip"
        counter += 1

    used_roots: set[str] = set()
    file_count = 0
    try:
        with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
            for p in valid_paths:
                root_arc = unique_arcname(p.name, used_roots)
                if p.is_file():
                    zf.write(p, arcname=root_arc)
                    file_count += 1
                elif p.is_dir():
                    added_any = False
                    for dirpath, _dirnames, filenames in os.walk(p):
                        dp = Path(dirpath)
                        rel_dir = dp.relative_to(p)
                        for fn in filenames:
                            fp = dp / fn
                            if fp.is_file() and not fp.is_symlink():
                                arc = str(Path(root_arc) / rel_dir / fn)
                                zf.write(fp, arcname=arc)
                                file_count += 1
                                added_any = True
                    if not added_any:
                        zf.writestr(root_arc.rstrip("/") + "/", b"")
        size = out_path.stat().st_size
        return {
            "ok": True,
            "path": str(out_path),
            "name": out_path.name,
            "count": file_count,
            "size": size,
            "sizeText": format_size(size),
        }
    except Exception as e:
        try:
            if out_path.exists():
                out_path.unlink()
        except Exception:
            pass
        return {"ok": False, "error": str(e)}


def main() -> int:
    parser = argparse.ArgumentParser(description="HaDE Quick Drop Shelf helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_probe = sub.add_parser("probe")
    p_probe.add_argument("--items-b64", required=True)

    p_title = sub.add_parser("fetch-title")
    p_title.add_argument("--id", required=True)
    p_title.add_argument("--url", required=True)

    p_zip = sub.add_parser("zip")
    p_zip.add_argument("--paths-b64", required=True)
    p_zip.add_argument("--out-dir", default="")

    args = parser.parse_args()
    if args.cmd == "probe":
        out = cmd_probe(args.items_b64)
    elif args.cmd == "fetch-title":
        out = cmd_fetch_title(args.id, args.url)
    elif args.cmd == "zip":
        out = cmd_zip(args.paths_b64, args.out_dir)
    else:
        out = {"ok": False, "error": "unknown command"}

    sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
