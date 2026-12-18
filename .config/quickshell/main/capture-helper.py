#!/usr/bin/env python3
"""Helper backend for HaDE native screenshot & screen recording overlay."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import time
from urllib.parse import urlencode

CACHE_DIR = Path.home() / ".cache" / "quickshell" / "clipboard"
SCREENSHOT_DIR = Path.home() / "Pictures" / "Screenshots"
RECORDING_DIR = Path.home() / "Videos" / "Recordings"
FREEZE_DIR = Path("/tmp")
OCR_VENV_PYTHON = Path.home() / ".local" / "share" / "quickshell-ocr" / ".venv" / "bin" / "python"
OCR_RUNNER = Path(__file__).resolve().parent / "ocr-runner.py"
OCR_DAEMON_SOCK = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "hade-ocr.sock"


def query_yomitoku_daemon(src: Path):
    if not OCR_DAEMON_SOCK.exists():
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(60.0)
            sock.connect(str(OCR_DAEMON_SOCK))
            payload = (json.dumps({"path": str(src), "engine": "yomitoku"}) + "\n").encode("utf-8")
            sock.sendall(payload)
            data = b""
            while b"\n" not in data:
                chunk = sock.recv(65536)
                if not chunk:
                    break
                data += chunk
        resp = json.loads(data.decode("utf-8").strip())
        if resp.get("ok"):
            return str(resp.get("text", "")).strip()
    except OSError:
        return None
    except Exception:
        return None
    return None


def has_yomitoku() -> bool:
    return OCR_VENV_PYTHON.is_file() and OCR_RUNNER.is_file()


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

    yomi_ok = has_yomitoku()
    tess_ok = bool(shutil.which("tesseract"))
    return {
        "monitors": monitors,
        "windows": windows,
        "focusedMonitor": focused_mon or (monitors[0]["name"] if monitors else ""),
        "hasTesseract": tess_ok,
        "hasYomitoku": yomi_ok,
        "defaultOcrEngine": "yomitoku" if yomi_ok else "tesseract",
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


def run_ocr(src: Path, requested_engine: str):
    yomi_ok = has_yomitoku()
    tess_ok = bool(shutil.which("tesseract"))

    engine = requested_engine if requested_engine in ("yomitoku", "tesseract") else ("yomitoku" if yomi_ok else "tesseract")
    if engine == "yomitoku" and not yomi_ok:
        engine = "tesseract"
    if engine == "tesseract" and not tess_ok and yomi_ok:
        engine = "yomitoku"

    if engine == "yomitoku" and yomi_ok:
        daemon_text = query_yomitoku_daemon(src)
        if daemon_text is not None:
            return daemon_text, "yomitoku"
        text = subprocess.check_output(
            [str(OCR_VENV_PYTHON), str(OCR_RUNNER), "yomitoku", str(src)],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=90,
        ).strip()
        return text, "yomitoku"

    if tess_ok:
        if OCR_VENV_PYTHON.is_file() and OCR_RUNNER.is_file():
            text = subprocess.check_output(
                [str(OCR_VENV_PYTHON), str(OCR_RUNNER), "tesseract", str(src)],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=30,
            ).strip()
        else:
            text = subprocess.check_output(
                ["tesseract", str(src), "stdout", "-l", "jpn+eng"],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=30,
            ).strip()
        return text, "tesseract"

    return None, ""


def cmd_finalize_shot(args):
    src = Path(args[0])
    flags = set()
    requested_engine = ""
    for a in args[1:]:
        if a.startswith("--ocr-engine="):
            requested_engine = a.split("=", 1)[1].strip().lower()
        else:
            flags.add(a)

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
        text, used_engine = run_ocr(src, requested_engine)
        if text is None:
            res["error"] = "Install YomiToku or tesseract for OCR."
        else:
            res["ocrText"] = text
            res["ocrEngine"] = used_engine
            engine_label = "YomiToku" if used_engine == "yomitoku" else "Tesseract"
            if not text:
                subprocess.run(["notify-send", "Screen text recognition", f"No text detected ({engine_label})."], check=False)
            elif "--translate" in flags:
                params = urlencode({"sl": "auto", "tl": "ja", "text": text[:3000], "op": "translate"})
                subprocess.run(["xdg-open", "https://translate.google.com/?" + params], check=False)
            else:
                out_txt = unique_path(SCREENSHOT_DIR, "OCR", ".txt")
                out_txt.write_text(text + "\n", encoding="utf-8")
                res["ocrPath"] = str(out_txt)
                subprocess.run(["notify-send", f"Text recognized ({engine_label})", f"Copied & saved to {out_txt.name}"], check=False)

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
