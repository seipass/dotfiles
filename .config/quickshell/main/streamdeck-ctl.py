#!/usr/bin/env python3
"""Control & config helper for HaDE StreamDeckPanel.qml."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HOME = Path.home()
BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "streamdeck.json"
DOTFILES_CONFIG = HOME / "dotfiles" / ".config" / "quickshell" / "main" / "streamdeck.json"
SERVICE_NAME = "hade-streamdeck.service"
ELGATO_VID = "0FD9"
MK2_PIDS = {"00A5", "0080", "00B9"}


def find_device():
    sys_hidraw = Path("/sys/class/hidraw")
    if not sys_hidraw.is_dir():
        return ""
    for entry in sorted(sys_hidraw.iterdir()):
        try:
            uevent = (entry / "device" / "uevent").read_text(encoding="utf-8", errors="ignore").upper()
        except OSError:
            continue
        if ELGATO_VID in uevent and any(pid in uevent for pid in MK2_PIDS):
            return f"/dev/{entry.name}"
    return ""


def is_service_active():
    try:
        res = subprocess.run(
            ["systemctl", "--user", "is-active", SERVICE_NAME],
            capture_output=True, text=True, timeout=2,
        )
        return res.stdout.strip() == "active"
    except Exception:
        return False


def read_config():
    if CONFIG_PATH.exists():
        try:
            return json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {"brightness": 75, "pages": [{"name": "MAIN", "keys": [{} for _ in range(15)]}]}


def write_config(data):
    text = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=CONFIG_PATH.parent, delete=False, encoding="utf-8") as f:
        f.write(text)
        tmp = f.name
    os.replace(tmp, CONFIG_PATH)
    if DOTFILES_CONFIG.parent.is_dir():
        try:
            shutil.copy2(CONFIG_PATH, DOTFILES_CONFIG)
        except OSError:
            pass


def emit_status(extra=None):
    out = {
        "serviceActive": is_service_active(),
        "devicePath": find_device(),
        "config": read_config(),
    }
    if extra:
        out.update(extra)
    print(json.dumps(out, ensure_ascii=False))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "status":
        emit_status()
    elif cmd == "save-arg" and len(sys.argv) > 2:
        data = json.loads(sys.argv[2])
        write_config(data)
        emit_status({"saved": True})
    elif cmd == "save":
        raw = sys.stdin.read()
        data = json.loads(raw)
        write_config(data)
        emit_status({"saved": True})
    elif cmd == "service" and len(sys.argv) > 2:
        action = sys.argv[2]
        if action in ("start", "stop", "restart"):
            subprocess.run(["systemctl", "--user", action, SERVICE_NAME], timeout=5)
        emit_status()
    else:
        print(json.dumps({"error": f"unknown command: {cmd}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
