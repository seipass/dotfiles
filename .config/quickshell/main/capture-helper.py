#!/usr/bin/env python3
"""Helper backend for HaDE native screenshot & screen recording overlay."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import time
from urllib.parse import urlencode

CACHE_DIR = Path.home() / ".cache" / "quickshell" / "clipboard"
SCREENSHOT_DIR = Path.home() / "Pictures" / "Screenshots"
RECORDING_DIR = Path.home() / "Videos" / "Recordings"
FREEZE_DIR = Path("/tmp")


def run_json(*args):
    return json.loads(subprocess.check_output(args, text=True, timeout=3))


def get_layout(freeze=False):
    monitors_raw = run_json("hyprctl", "monitors", "-j")
    clients_raw = run_json("hyprctl", "clients", "-j")
    monitors = []
    active_ws = set()
    focused_mon = ""
    mon_map = {}

    for m in monitors_raw:
        w, h = int(m["width"]), int(m["height"])
        if int(m.get("transform", 0)) % 2:
            w, h = h, w
        scale = float(m.get("scale", 1.0) or 1.0)
        lw = round(w / scale)
        lh = round(h / scale)
        entry = {
            "name": m["name"],
            "id": int(m.get("id", 0)),
            "x": int(m["x"]),
            "y": int(m["y"]),
            "w": lw,
            "h": lh,
            "scale": scale,
            "focused": bool(m.get("focused")),
            "freezePath": "",
        }
        monitors.append(entry)
        mon_map[m["name"]] = entry
        if entry["focused"]:
            focused_mon = m["name"]
        ws = (m.get("activeWorkspace") or {}).get("id")
        if ws is not None:
            active_ws.add(ws)
        spec = (m.get("specialWorkspace") or {}).get("id")
        if spec:
            active_ws.add(spec)

    session_token = ""
    if freeze and monitors:
        session_token = str(time.time_ns())
        cmd_cleanup()

        def snap(mon):
            p = FREEZE_DIR / f"hade-cap-{mon['name']}-{session_token}.png"
            subprocess.run(["grim", "-o", mon["name"], str(p)], check=True, timeout=4)
            return mon["name"], str(p)

        with ThreadPoolExecutor(max_workers=len(monitors)) as pool:
            for name, path in pool.map(snap, monitors):
                mon_map[name]["freezePath"] = path

    windows = []
    # Reverse order? hyprctl clients is usually ordered; focusHistoryID ascending puts frontmost first
    sorted_clients = sorted(clients_raw, key=lambda c: int(c.get("focusHistoryID", 999)))
    for c in sorted_clients:
        if not c.get("mapped") or c.get("hidden"):
            continue
        ws_id = (c.get("workspace") or {}).get("id")
        if ws_id not in active_ws:
            continue
        at = c.get("at") or [0, 0]
        size = c.get("size") or [0, 0]
        if size[0] < 16 or size[1] < 16:
            continue
        mon_id = c.get("monitor")
        mon_obj = next((m for m in monitors if m["id"] == mon_id), None)
        if not mon_obj:
            continue
        windows.append({
            "address": c.get("address", ""),
            "title": c.get("title") or c.get("class") or "Window",
            "class": c.get("class") or "",
            "monitor": mon_obj["name"],
            "x": int(at[0]) - mon_obj["x"],
            "y": int(at[1]) - mon_obj["y"],
            "w": int(size[0]),
            "h": int(size[1]),
        })

    return {
        "monitors": monitors,
        "windows": windows,
        "focusedMonitor": focused_mon or (monitors[0]["name"] if monitors else ""),
        "hasTesseract": bool(shutil.which("tesseract")),
        "sessionToken": session_token,
    }


def png_dims(data):
    if len(data) >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", data[16:24])
        return w, h
    return 0, 0


def unique_path(folder: Path, prefix: str, ext: str) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    cand = folder / f"{prefix}_{stamp}{ext}"
    idx = 1
    while cand.exists():
        cand = folder / f"{prefix}_{stamp}_{idx}{ext}"
        idx += 1
    return cand


def cmd_finalize_shot(args):
    src = Path(args[0])
    flags = set(args[1:])
    if not src.is_file():
        raise FileNotFoundError(f"Missing source screenshot: {src}")

    data = src.read_bytes()
    w, h = png_dims(data)
    res = {"savedPath": "", "clipboardPath": "", "width": w, "height": h, "size": len(data)}

    if "--save" in flags or "--search" in flags:
        dst = unique_path(SCREENSHOT_DIR, "Screenshot", ".png")
        shutil.copyfile(src, dst)
        res["savedPath"] = str(dst)

    if "--copy" in flags:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        digest = hashlib.sha256(data).hexdigest()[:16]
        clip_path = CACHE_DIR / f"{digest}.png"
        if not clip_path.exists():
            clip_path.write_bytes(data)
        res["clipboardPath"] = str(clip_path)
        res["digest"] = digest

    if "--ocr" in flags or "--translate" in flags:
        if not shutil.which("tesseract"):
            res["error"] = "Install tesseract and its language data for OCR."
        else:
            text = subprocess.check_output(["tesseract", str(src), "stdout"], text=True, timeout=30).strip()
            res["ocrText"] = text
            if not text:
                subprocess.run(["notify-send", "Screen text recognition", "No text detected in selection."], check=False)
            elif "--translate" in flags:
                params = urlencode({"sl": "auto", "tl": "ja", "text": text[:3000], "op": "translate"})
                subprocess.run(["xdg-open", "https://translate.google.com/?" + params], check=False)
            else:
                out_txt = unique_path(SCREENSHOT_DIR, "OCR", ".txt")
                out_txt.write_text(text + "\n", encoding="utf-8")
                res["ocrPath"] = str(out_txt)
                subprocess.run(["notify-send", "Text recognized", f"Copied & saved to {out_txt.name}"], check=False)

    if "--search" in flags and res["savedPath"]:
        subprocess.run(["xdg-open", "https://lens.google.com/"], check=False)
        subprocess.run(["notify-send", "Image search", f"Upload screenshot:\n{res['savedPath']}"], check=False)

    try:
        src.unlink()
    except OSError:
        pass
    print(json.dumps(res))


def cmd_cleanup(token=""):
    pattern = f"hade-cap-*-{token}.png" if token else "hade-cap-*.png"
    for p in FREEZE_DIR.glob(pattern):
        try:
            p.unlink()
        except OSError:
            pass


def cmd_record_path():
    p = unique_path(RECORDING_DIR, "Recording", ".mp4")
    print(str(p))


if __name__ == "__main__":
    action = sys.argv[1] if len(sys.argv) > 1 else ""
    if action == "prepare":
        print(json.dumps(get_layout(freeze=True)))
    elif action == "layout":
        print(json.dumps(get_layout(freeze=False)))
    elif action == "finalize-shot":
        cmd_finalize_shot(sys.argv[2:])
    elif action == "cleanup":
        cmd_cleanup(sys.argv[2] if len(sys.argv) > 2 else "")
    elif action == "record-path":
        cmd_record_path()
    else:
        print("Unknown action", file=sys.stderr)
        sys.exit(2)
