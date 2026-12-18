#!/usr/bin/env python3
"""HaDE native Elgato Stream Deck MK.2 daemon.

Zero external Python dependencies: communicates directly over /dev/hidraw*,
renders Material 3 Expressive SVG tiles via rsvg-convert + ffmpeg, syncs with
HaDE's live Material You palette, Hyprland IPC, Quickshell IPC, and PipeWire.
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import select
import signal
import socket
import subprocess
import sys
import threading
import time
try:
    import dbus
except ImportError:
    dbus = None
from xml.sax.saxutils import escape as xml_escape

HOME = Path.home()
BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "streamdeck.json"
PALETTE_CSS_PATH = HOME / ".config" / "gtk-4.0" / "shell-palette.css"
ACCENT_PATH = HOME / ".config" / "hypr" / "generated-accent"
AI_USAGE_SCRIPT = BASE_DIR / "ai-usage.py"

ELGATO_VID = "0FD9"
MK2_PIDS = {"00A5", "0080", "00B9"}
KEY_COUNT = 15
KEY_SIZE = 72
PACKET_SIZE = 1024
HEADER_SIZE = 8
PAYLOAD_SIZE = PACKET_SIZE - HEADER_SIZE
LONG_PRESS_SEC = 0.55

DEFAULT_PALETTE = {
    "surface": "#11151a",
    "surfaceContainer": "#1c2027",
    "surfaceContainerHigh": "#272c35",
    "primary": "#afc4e9",
    "primaryContainer": "#344664",
    "onPrimary": "#17243a",
    "onSurface": "#e1e4ea",
    "onSurfaceVariant": "#b8c0ce",
    "outlineVariant": "#404754",
    "danger": "#f2b8b5",
    "onDanger": "#601410",
}

# Minimalist Material-style 24x24 SVG paths
ICONS = {
    "camera": '<path d="M9 3L7.17 5H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-3.17L15 3H9zm3 15a5 5 0 1 1 0-10 5 5 0 0 1 0 10zm0-2a3 3 0 1 0 0-6 3 3 0 0 0 0 6z"/>',
    "record": '<circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="10" fill="none" stroke="currentColor" stroke-width="1.8"/>',
    "launcher": '<path d="M4 4h6v6H4V4zm10 0h6v6h-6V4zM4 14h6v6H4v-6zm10 3a3 3 0 1 1 6 0 3 3 0 0 1-6 0z"/>',
    "clipboard": '<path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"/><rect x="8" y="2" width="8" height="4" rx="1"/>',
    "tools": '<path d="M3 17v2h6v-2H3zM3 5v2h10V5H3zm10 16v-2h8v-2h-8v-2h-2v6h2zM7 9v2H3v2h4v2h2V9H7zm14 4v-2H11v2h10zm-6-4h2V7h4V5h-4V3h-2v6z"/>',
    "island": '<rect x="2" y="7" width="20" height="10" rx="5"/><circle cx="8" cy="12" r="2" fill="#11151a"/>',
    "palette": '<path d="M12 3a9 9 0 0 0 0 18h1.5a2.5 2.5 0 0 0 0-5H12a2 2 0 0 1-2-2 2 2 0 0 1 2-2h4a5 5 0 0 0 5-5c0-2.76-4.03-4-9-4zm-4.5 9a1.5 1.5 0 1 1 0-3 1.5 1.5 0 0 1 0 3zm3-4a1.5 1.5 0 1 1 0-3 1.5 1.5 0 0 1 0 3zm5 0a1.5 1.5 0 1 1 0-3 1.5 1.5 0 0 1 0 3z"/>',
    "settings": '<path d="M19.14 12.94a7.49 7.49 0 0 0 .05-.94 7.49 7.49 0 0 0-.05-.94l2.03-1.58a.5.5 0 0 0 .12-.64l-1.92-3.32a.5.5 0 0 0-.6-.22l-2.39.96a7.28 7.28 0 0 0-1.63-.94l-.36-2.54a.49.49 0 0 0-.49-.42h-3.84a.49.49 0 0 0-.49.42l-.36 2.54c-.58.23-1.12.55-1.63.94l-2.39-.96a.5.5 0 0 0-.6.22L2.71 8.84a.5.5 0 0 0 .12.64l2.03 1.58a7.49 7.49 0 0 0-.05.94c0 .32.02.63.05.94l-2.03 1.58a.5.5 0 0 0-.12.64l1.92 3.32a.5.5 0 0 0 .6.22l2.39-.96c.5.39 1.05.71 1.63.94l.36 2.54c.05.24.25.42.49.42h3.84c.24 0 .44-.18.49-.42l.36-2.54c.58-.23 1.13-.55 1.63-.94l2.39.96a.5.5 0 0 0 .6-.22l1.92-3.32a.5.5 0 0 0-.12-.64l-2.03-1.58zM12 15.5A3.5 3.5 0 1 1 12 8.5a3.5 3.5 0 0 1 0 7z"/>',
    "vol_down": '<path d="M18.5 12A4.5 4.5 0 0 0 16 7.97v8.05c1.48-.73 2.5-2.25 2.5-4.02zM5 9v6h4l5 5V4L9 9H5z"/>',
    "vol_up": '<path d="M3 9v6h4l5 5V4L7 9H3zm13.5 3A4.5 4.5 0 0 0 14 7.97v8.05c1.48-.73 2.5-2.25 2.5-4.02zM14 3.23v2.06c2.89.86 5 3.54 5 6.71s-2.11 5.85-5 6.71v2.06c4.01-.91 7-4.49 7-8.77s-2.99-7.86-7-8.77z"/>',
    "vol_mute": '<path d="M16.5 12A4.5 4.5 0 0 0 14 7.97v2.21l2.45 2.45c.03-.2.05-.41.05-.63zm2.5 0c0 .94-.2 1.82-.54 2.64l1.51 1.51A8.8 8.8 0 0 0 21 12c0-4.28-2.99-7.86-7-8.77v2.06c2.89.86 5 3.54 5 6.71zM4.27 3L3 4.27 7.73 9H3v6h4l5 5v-6.73l4.25 4.25c-.67.52-1.42.93-2.25 1.18v2.06a8.99 8.99 0 0 0 3.69-1.81L19.73 21 21 19.73l-9-9L4.27 3zM12 4L9.91 6.09 12 8.18V4z"/>',
    "mic": '<path d="M12 14a3 3 0 0 0 3-3V5a3 3 0 0 0-6 0v6a3 3 0 0 0 3 3zm5-3a5 5 0 0 1-10 0H5a7 7 0 0 0 6 6.92V21h2v-3.08A7 7 0 0 0 19 11h-2z"/>',
    "mic_off": '<path d="M19 11h-1.7c0 .74-.16 1.43-.43 2.05l1.23 1.23c.56-.98.9-2.09.9-3.28zm-4.02.17c0-.06.02-.11.02-.17V5a3 3 0 0 0-5.94-.6l5.92 5.92zM4.27 3L3 4.27l6.01 6.01V11a3 3 0 0 0 3 3c.22 0 .44-.03.65-.08l1.66 1.66c-.71.33-1.5.52-2.31.52a5 5 0 0 1-5-5H5a7 7 0 0 0 6 6.92V21h2v-3.08c.91-.13 1.77-.45 2.54-.9L19.73 21 21 19.73 4.27 3z"/>',
    "play": '<path d="M8 5v14l11-7z"/>',
    "pause": '<path d="M6 19h4V5H6v14zm8-14v14h4V5h-4z"/>',
    "prev": '<path d="M6 6h2v12H6zm3.5 6l8.5 6V6z"/>',
    "next": '<path d="M6 18l8.5-6L6 6v12zM16 6v12h2V6h-2z"/>',
    "scratchpad": '<path d="M4 6h16v12H4V6zm2 2v8h12V8H6zm2 2h8v2H8v-2z"/>',
    "float": '<path d="M4 4h10v8H4V4zm6 8h10v8H10v-8z"/>',
    "fullscreen": '<path d="M7 14H5v5h5v-2H7v-3zm-2-4h2V7h3V5H5v5zm12 7h-3v2h5v-5h-2v3zM14 5v2h3v3h2V5h-5z"/>',
    "terminal": '<path d="M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zm2.5 4.5L10 12l-3.5 2.5 1 1.4L12.6 12 7.5 8.1l-1 1.4zM13 15h5v-1.8h-5V15z"/>',
    "folder": '<path d="M10 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-8l-2-2z"/>',
    "bell": '<path d="M12 22a2 2 0 0 0 2-2h-4a2 2 0 0 0 2 2zm6-6v-5a6 6 0 0 0-5-5.91V4a1 1 0 1 0-2 0v1.09A6 6 0 0 0 6 11v5l-2 2v1h16v-1l-2-2z"/>',
    "close": '<path d="M18.3 5.71a1 1 0 0 0-1.41 0L12 10.59 7.11 5.7A1 1 0 0 0 5.7 7.11L10.59 12 5.7 16.89a1 1 0 1 0 1.41 1.41L12 13.41l4.89 4.89a1 1 0 0 0 1.41-1.41L13.41 12l4.89-4.89a1 1 0 0 0 0-1.4z"/>',
    "arrow_right": '<path d="M10 6L8.59 7.41 13.17 12l-4.58 4.59L10 18l6-6z"/>',
    "arrow_left": '<path d="M15.41 7.41L14 6l-6 6 6 6 1.41-1.41L10.83 12z"/>',
    "sun_up": '<path d="M12 7a5 5 0 1 0 0 10 5 5 0 0 0 0-10zm0-5v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32l1.41 1.41M2 12h2m16 0h2M4.93 19.07l1.41-1.41m11.32-11.32l1.41-1.41" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    "sun_down": '<path d="M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8zm0-4v1.5m0 13V20M4 12h1.5m13 0H20" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    "emoji": '<circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><circle cx="9" cy="10" r="1.3"/><circle cx="15" cy="10" r="1.3"/><path d="M8.5 14.5c1 1.5 2.2 2.2 3.5 2.2s2.5-.7 3.5-2.2" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/>',
    "shelf": '<path d="M4 16h16v4H4v-4zm3-9l5 5 5-5h-3.5V3h-3v4H7z"/>',
    "split": '<path d="M3 5h8v14H3V5zm10 0h8v6h-8V5zm0 8h8v6h-8v-6z"/>',
    "ai": '<path d="M12 2l2.4 6.6L21 11l-6.6 2.4L12 20l-2.4-6.6L3 11l6.6-2.4L12 2z"/>',
}


def hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix_hex(a, b, t):
    r1, g1, b1 = hex_to_rgb(a)
    r2, g2, b2 = hex_to_rgb(b)
    return "#{:02x}{:02x}{:02x}".format(
        round(r1 + (r2 - r1) * t),
        round(g1 + (g2 - g1) * t),
        round(b1 + (b2 - b1) * t),
    )


def get_runtime_env():
    env = os.environ.copy()
    uid = os.getuid()
    runtime_dir = env.get("XDG_RUNTIME_DIR") or f"/run/user/{uid}"
    env["XDG_RUNTIME_DIR"] = runtime_dir
    if not env.get("DBUS_SESSION_BUS_ADDRESS"):
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={runtime_dir}/bus"

    if not env.get("WAYLAND_DISPLAY"):
        rt = Path(runtime_dir)
        for sock in sorted(rt.glob("wayland-*")):
            if not sock.name.endswith(".lock"):
                env["WAYLAND_DISPLAY"] = sock.name
                break

    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        hypr_dir = Path(runtime_dir) / "hypr"
        if hypr_dir.is_dir():
            sigs = sorted(
                (p for p in hypr_dir.iterdir() if p.is_dir()),
                key=lambda p: p.stat().st_mtime,
                reverse=True,
            )
            if sigs:
                env["HYPRLAND_INSTANCE_SIGNATURE"] = sigs[0].name
    return env


def load_palette():
    pal = DEFAULT_PALETTE.copy()
    if PALETTE_CSS_PATH.exists():
        try:
            text = PALETTE_CSS_PATH.read_text(encoding="utf-8", errors="ignore")
            mapping = {
                "surface": r"--window-bg-color:\s*(#[0-9a-fA-F]{6})",
                "surfaceContainer": r"--card-bg-color:\s*(#[0-9a-fA-F]{6})",
                "surfaceContainerHigh": r"--popover-bg-color:\s*(#[0-9a-fA-F]{6})",
                "primary": r"--accent-bg-color:\s*(#[0-9a-fA-F]{6})",
                "onPrimary": r"--accent-fg-color:\s*(#[0-9a-fA-F]{6})",
                "onSurface": r"--window-fg-color:\s*(#[0-9a-fA-F]{6})",
                "outlineVariant": r"scrollbar_outline_color\s+(#[0-9a-fA-F]{6})",
            }
            for key, pat in mapping.items():
                m = re.search(pat, text)
                if m:
                    pal[key] = m.group(1).lower()
            pal["primaryContainer"] = mix_hex(pal["surfaceContainerHigh"], pal["primary"], 0.28)
            pal["onSurfaceVariant"] = mix_hex(pal["onSurface"], pal["surface"], 0.30)
            return pal
        except OSError:
            pass
    if ACCENT_PATH.exists():
        try:
            raw = ACCENT_PATH.read_text().strip().lstrip("#")
            if re.fullmatch(r"[0-9a-fA-F]{6}", raw):
                pal["primary"] = "#" + raw.lower()
                pal["primaryContainer"] = mix_hex(pal["surfaceContainerHigh"], pal["primary"], 0.28)
        except OSError:
            pass
    return pal


class StreamDeckMK2:
    """Minimal pure-Python /dev/hidraw driver for Elgato Stream Deck MK.2."""

    def __init__(self):
        self.fd = None
        self.path = None
        self.lock = threading.Lock()

    @staticmethod
    def find_device():
        sys_hidraw = Path("/sys/class/hidraw")
        if not sys_hidraw.is_dir():
            return None
        for entry in sorted(sys_hidraw.iterdir()):
            uevent_path = entry / "device" / "uevent"
            try:
                uevent = uevent_path.read_text(encoding="utf-8", errors="ignore").upper()
            except OSError:
                continue
            if ELGATO_VID in uevent and any(pid in uevent for pid in MK2_PIDS):
                dev = f"/dev/{entry.name}"
                if os.access(dev, os.R_OK | os.W_OK):
                    return dev
        return None

    def open(self):
        dev = self.find_device()
        if not dev:
            return False
        try:
            self.fd = os.open(dev, os.O_RDWR | os.O_NONBLOCK)
            self.path = dev
            return True
        except OSError:
            self.fd = None
            self.path = None
            return False

    def close(self):
        with self.lock:
            if self.fd is not None:
                try:
                    os.close(self.fd)
                except OSError:
                    pass
                self.fd = None
                self.path = None

    @staticmethod
    def _hidiocsfeature(length):
        return 0xC0004806 | (length << 16)

    def set_brightness(self, percent):
        pct = max(0, min(100, int(percent)))
        buf = bytearray(32)
        buf[0] = 0x03
        buf[1] = 0x08
        buf[2] = pct
        with self.lock:
            if self.fd is None:
                return False
            try:
                fcntl.ioctl(self.fd, self._hidiocsfeature(32), buf)
                return True
            except OSError:
                return False

    def reset(self):
        buf = bytearray(32)
        buf[0] = 0x03
        buf[1] = 0x02
        with self.lock:
            if self.fd is None:
                return False
            try:
                fcntl.ioctl(self.fd, self._hidiocsfeature(32), buf)
                return True
            except OSError:
                return False

    def set_key_image(self, key_index, jpeg_bytes):
        if not (0 <= key_index < KEY_COUNT):
            return False
        with self.lock:
            if self.fd is None:
                return False
            try:
                page = 0
                offset = 0
                total = len(jpeg_bytes)
                while offset < total:
                    chunk = jpeg_bytes[offset:offset + PAYLOAD_SIZE]
                    is_last = 1 if (offset + len(chunk)) >= total else 0
                    pkt = bytearray(PACKET_SIZE)
                    pkt[0] = 0x02
                    pkt[1] = 0x07
                    pkt[2] = key_index
                    pkt[3] = is_last
                    pkt[4] = len(chunk) & 0xFF
                    pkt[5] = (len(chunk) >> 8) & 0xFF
                    pkt[6] = page & 0xFF
                    pkt[7] = (page >> 8) & 0xFF
                    pkt[8:8 + len(chunk)] = chunk
                    os.write(self.fd, pkt)
                    offset += len(chunk)
                    page += 1
                return True
            except OSError:
                return False

    def read_keys(self, timeout=0.1):
        fd = self.fd
        if fd is None:
            return None
        try:
            r, _, _ = select.select([fd], [], [], timeout)
            if not r:
                return []
            data = os.read(fd, 512)
            if len(data) >= 4 + KEY_COUNT and data[0] == 0x01:
                return [bool(b) for b in data[4:4 + KEY_COUNT]]
            return []
        except BlockingIOError:
            return []
        except OSError:
            return None


class KeyRenderer:
    """Renders Material 3 Expressive SVG tiles into rotated 72x72 JPEGs."""

    def __init__(self):
        self.cache = {}
        self.cache_lock = threading.Lock()
        self.pool = ThreadPoolExecutor(max_workers=4)

    def clear_cache(self):
        with self.cache_lock:
            self.cache.clear()

    def svg_to_jpeg(self, svg_str):
        key = hashlib.blake2b(svg_str.encode("utf-8"), digest_size=12).digest()
        with self.cache_lock:
            cached = self.cache.get(key)
        if cached is not None:
            return cached

        p1 = subprocess.run(
            ["rsvg-convert", "-w", str(KEY_SIZE * 2), "-h", str(KEY_SIZE * 2), "-f", "png"],
            input=svg_str.encode("utf-8"),
            capture_output=True,
            check=True,
        )
        p2 = subprocess.run(
            [
                "ffmpeg", "-v", "error",
                "-f", "image2pipe", "-vcodec", "png", "-i", "pipe:0",
                "-vf", f"scale={KEY_SIZE}:{KEY_SIZE}:flags=lanczos,hflip,vflip",
                "-f", "image2pipe", "-vcodec", "ppm",
                "pipe:1",
            ],
            input=p1.stdout,
            capture_output=True,
            check=True,
        )
        p3 = subprocess.run(
            ["cjpeg", "-quality", "90", "-baseline", "-sample", "2x2"],
            input=p2.stdout,
            capture_output=True,
            check=True,
        )
        jpeg = p3.stdout
        with self.cache_lock:
            if len(self.cache) > 256:
                self.cache.clear()
            self.cache[key] = jpeg
        return jpeg

    def build_svg(self, pal, *, title="", value="", subtitle="", icon="", active=False,
                  pressed=False, accent_override="", progress=None, dot=False, danger=False):
        primary = accent_override or pal["primary"]
        if danger:
            bg = pal["danger"] if (active or pressed) else pal["surfaceContainer"]
            fg = pal["onDanger"] if (active or pressed) else pal["danger"]
            sub_fg = pal["onDanger"] if (active or pressed) else pal["onSurfaceVariant"]
            border = pal["danger"]
        elif pressed:
            bg = primary
            fg = pal["onPrimary"]
            sub_fg = pal["onPrimary"]
            border = primary
        elif active:
            bg = pal["primaryContainer"]
            fg = primary
            sub_fg = pal["onSurface"]
            border = primary
        else:
            bg = pal["surfaceContainer"]
            fg = pal["onSurface"]
            sub_fg = pal["onSurfaceVariant"]
            border = accent_override or pal["outlineVariant"]

        parts = [
            f'<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 72 72">',
            f'<rect width="72" height="72" fill="{pal["surface"]}"/>',
            f'<rect x="3" y="3" width="66" height="66" rx="16" fill="{bg}" stroke="{border}" stroke-width="{"2.2" if (active or pressed or accent_override) else "1.4"}"/>',
        ]

        if dot:
            dot_col = pal["onPrimary"] if pressed else primary
            parts.append(f'<circle cx="58" cy="14" r="3.5" fill="{dot_col}"/>')

        if progress is not None:
            pct = max(0.0, min(100.0, float(progress)))
            bar_w = round(48 * pct / 100.0, 1)
            track_col = pal["surface"] if not pressed else pal["onPrimary"]
            fill_col = pal["danger"] if (danger and not active) else (pal["onPrimary"] if pressed else primary)
            parts.append(f'<rect x="12" y="57" width="48" height="4.5" rx="2.25" fill="{track_col}" opacity="0.55"/>')
            if bar_w > 0:
                parts.append(f'<rect x="12" y="57" width="{bar_w}" height="4.5" rx="2.25" fill="{fill_col}"/>')

        if value:
            val_esc = xml_escape(str(value))
            font_sz = 23 if len(str(value)) <= 3 else (18 if len(str(value)) <= 5 else 14)
            y_val = 36 if subtitle else (41 if progress is None else 35)
            if title:
                parts.append(
                    f'<text x="36" y="18" text-anchor="middle" font-family="&apos;Google Sans Flex&apos;, &apos;Noto Sans CJK JP&apos;, sans-serif" letter-spacing="0.35" '
                    f'font-size="9.5" font-weight="700" fill="{sub_fg}">{xml_escape(title)}</text>'
                )
                y_val = 43 if progress is None else 39
            parts.append(
                f'<text x="36" y="{y_val}" text-anchor="middle" font-family="&apos;Ndot 55&apos;, &apos;Doto&apos;, sans-serif" letter-spacing="0.4" '
                f'font-size="{font_sz}" fill="{fg}">{val_esc}</text>'
            )
            if subtitle:
                parts.append(
                    f'<text x="36" y="{"53" if progress is not None else "58"}" text-anchor="middle" '
                    f'font-family="&apos;Google Sans Flex&apos;, &apos;Noto Sans CJK JP&apos;, sans-serif" letter-spacing="0.35" font-size="9.5" font-weight="600" fill="{sub_fg}">'
                    f'{xml_escape(subtitle)}</text>'
                )
        elif icon and icon in ICONS:
            icon_col = fg if (active or pressed or danger) else (accent_override or primary)
            y_off = 13 if title else 21
            scale = 1.15 if title else 1.3
            x_off = round((72 - 24 * scale) / 2, 1)
            parts.append(
                f'<g transform="translate({x_off},{y_off}) scale({scale})" fill="{icon_col}" color="{icon_col}">'
                f'{ICONS[icon]}</g>'
            )
            if title:
                parts.append(
                    f'<text x="36" y="58" text-anchor="middle" font-family="&apos;Google Sans Flex&apos;, &apos;Noto Sans CJK JP&apos;, sans-serif" letter-spacing="0.35" '
                    f'font-size="10" font-weight="700" fill="{sub_fg if not (active or pressed) else fg}">'
                    f'{xml_escape(title)}</text>'
                )
        elif title:
            parts.append(
                f'<text x="36" y="40" text-anchor="middle" font-family="&apos;Google Sans Flex&apos;, &apos;Noto Sans CJK JP&apos;, sans-serif" letter-spacing="0.35" '
                f'font-size="11.5" font-weight="700" fill="{fg}">{xml_escape(title)}</text>'
            )

        parts.append("</svg>")
        return "".join(parts)



def _get_mpris_players():
    if dbus is None:
        return []
    try:
        if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
            os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path=/run/user/{os.getuid()}/bus"
        bus = dbus.SessionBus()
        names = [str(n) for n in bus.list_names() if str(n).startswith("org.mpris.MediaPlayer2.")]
        players = []
        for name in names:
            try:
                obj = bus.get_object(name, "/org/mpris/MediaPlayer2")
                props = dbus.Interface(obj, "org.freedesktop.DBus.Properties")
                status = str(props.Get("org.mpris.MediaPlayer2.Player", "PlaybackStatus"))
                players.append((status == "Playing", status, obj))
            except Exception:
                continue
        players.sort(key=lambda x: not x[0])
        return players
    except Exception:
        return []


def mpris_status():
    players = _get_mpris_players()
    return players[0][1] if players else "Stopped"


def mpris_call(method):
    players = _get_mpris_players()
    if not players:
        return False
    try:
        iface = dbus.Interface(players[0][2], "org.mpris.MediaPlayer2.Player")
        getattr(iface, method)()
        return True
    except Exception:
        return False


class HaDEState:
    """Tracks live Hyprland, PipeWire, MPRIS, system, and AI quota telemetry."""

    def __init__(self):
        self.lock = threading.Lock()
        self.active_ws = 1
        self.occupied_ws = set()
        self.focused_monitor = "HDMI-A-1"
        self.active_floating = False
        self.active_fullscreen = False
        self.scratchpad_open = False
        self.volume = 0
        self.muted = False
        self.mic_muted = False
        self.media_status = "Stopped"
        self.palette_mode = "auto"
        self.capture_mode = ""
        self.recording_active = False
        self.cpu_pct = 0
        self.ram_pct = 0
        self.ai_providers = []
        self.ai_index = 0
        self._prev_cpu = None
        self.palette = load_palette()

    def refresh_hyprland(self):
        env = get_runtime_env()
        try:
            out = subprocess.check_output(["hyprctl", "activeworkspace", "-j"], env=env, timeout=1.5)
            data = json.loads(out)
            ws_id = int(data.get("id", 1))
            mon = data.get("monitor") or self.focused_monitor
            out2 = subprocess.check_output(["hyprctl", "workspaces", "-j"], env=env, timeout=1.5)
            wss = json.loads(out2)
            occ = {int(w["id"]) for w in wss if w.get("windows", 0) > 0}
            floating = False
            fullscreen = False
            scratch_open = False
            try:
                aw = json.loads(subprocess.check_output(["hyprctl", "activewindow", "-j"], env=env, timeout=1.0))
                if isinstance(aw, dict):
                    floating = bool(aw.get("floating", False))
                    fullscreen = bool(aw.get("fullscreen", 0))
            except Exception:
                pass
            try:
                mons = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"], env=env, timeout=1.0))
                for m in mons:
                    if m.get("focused"):
                        sp = (m.get("specialWorkspace") or {}).get("name", "")
                        scratch_open = bool(sp)
                        break
            except Exception:
                pass
            with self.lock:
                self.active_ws = ws_id
                self.occupied_ws = occ
                self.focused_monitor = mon
                self.active_floating = floating
                self.active_fullscreen = fullscreen
                self.scratchpad_open = scratch_open
        except Exception:
            pass

    def refresh_audio(self):
        env = get_runtime_env()
        try:
            out = subprocess.check_output(
                ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], env=env, timeout=1.0
            ).decode()
            m = re.search(r"Volume:\s*([0-9.]+)", out)
            vol = round(float(m.group(1)) * 100) if m else 0
            muted = "[MUTED]" in out

            out_mic = subprocess.check_output(
                ["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], env=env, timeout=1.0
            ).decode()
            mic_muted = "[MUTED]" in out_mic

            with self.lock:
                self.volume = vol
                self.muted = muted
                self.mic_muted = mic_muted
        except Exception:
            pass

    def refresh_media(self):
        status = mpris_status()
        with self.lock:
            self.media_status = status

    def refresh_sys(self):
        try:
            with open("/proc/stat", "r", encoding="utf-8") as f:
                parts = [int(x) for x in f.readline().split()[1:]]
            idle = parts[3] + (parts[4] if len(parts) > 4 else 0)
            total = sum(parts)
            cpu_pct = self.cpu_pct
            if self._prev_cpu is not None:
                dt = total - self._prev_cpu[0]
                di = idle - self._prev_cpu[1]
                if dt > 0:
                    cpu_pct = round((dt - di) * 100 / dt)
            self._prev_cpu = (total, idle)

            mem = {}
            with open("/proc/meminfo", "r", encoding="utf-8") as f:
                for line in f:
                    k, v = line.split(":", 1)
                    mem[k] = int(v.strip().split()[0])
            mtot = mem.get("MemTotal", 1)
            mavail = mem.get("MemAvailable", 0)
            ram_pct = round((mtot - mavail) * 100 / mtot)

            with self.lock:
                self.cpu_pct = cpu_pct
                self.ram_pct = ram_pct
        except Exception:
            pass

    def refresh_capture(self):
        env = get_runtime_env()
        try:
            out = subprocess.check_output(
                ["qs", "ipc", "--config", "main", "call", "capture", "status"],
                env=env, stderr=subprocess.DEVNULL, timeout=1.2,
            ).decode().strip()
            if "|" in out:
                mode, rec = out.split("|", 1)
                with self.lock:
                    self.capture_mode = mode.strip()
                    self.recording_active = (rec.strip() == "1")
        except Exception:
            pass

    def refresh_palette_mode(self):
        env = get_runtime_env()
        try:
            out = subprocess.check_output(
                ["qs", "ipc", "--config", "main", "call", "palette", "status"],
                env=env, stderr=subprocess.DEVNULL, timeout=1.2,
            ).decode().strip()
            if "|" in out:
                with self.lock:
                    self.palette_mode = out.split("|", 1)[0]
        except Exception:
            pass

    def refresh_ai_usage(self):
        if not AI_USAGE_SCRIPT.exists():
            return
        try:
            out = subprocess.check_output(
                ["python3", str(AI_USAGE_SCRIPT)],
                stderr=subprocess.DEVNULL, timeout=8.0,
            ).decode()
            data = json.loads(out)
            active = []
            for p in data.get("providers", []):
                if p.get("installed") and p.get("windows"):
                    w = p["windows"][0]
                    active.append({
                        "short": p.get("short", p.get("id", "AI").upper()),
                        "used": int(w.get("used", 0)),
                        "label": w.get("label", "5h"),
                    })
            if active:
                with self.lock:
                    self.ai_providers = active
        except Exception:
            pass


class StreamDeckDaemon:
    def __init__(self):
        self.deck = StreamDeckMK2()
        self.renderer = KeyRenderer()
        self.state = HaDEState()
        self.stop_event = threading.Event()
        self.dirty_event = threading.Event()
        self.config = {}
        self.config_mtime = 0.0
        self.palette_mtime = 0.0
        self.page_index = 0
        self.brightness = 75
        self.pressed_keys = [False] * KEY_COUNT
        self.press_times = [0.0] * KEY_COUNT
        self.long_fired = [False] * KEY_COUNT
        self.last_rendered_svg = [None] * KEY_COUNT
        self.recording = False
        self.load_config(force=True)

    def load_config(self, force=False):
        try:
            mtime = CONFIG_PATH.stat().st_mtime
        except OSError:
            return False
        if not force and mtime == self.config_mtime:
            return False
        try:
            data = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
            self.config = data
            self.config_mtime = mtime
            new_br = int(data.get("brightness", 75))
            if new_br != self.brightness:
                self.brightness = new_br
                self.deck.set_brightness(self.brightness)
            pages = data.get("pages", [])
            if "activePage" in data and isinstance(data["activePage"], int) and 0 <= data["activePage"] < len(pages):
                self.page_index = data["activePage"]
            elif self.page_index >= len(pages):
                self.page_index = 0
            self.last_rendered_svg = [None] * KEY_COUNT
            self.dirty_event.set()
            return True
        except Exception as exc:
            print(f"[streamdeck] config error: {exc}", file=sys.stderr, flush=True)
            return False

    def check_palette(self):
        try:
            m1 = PALETTE_CSS_PATH.stat().st_mtime if PALETTE_CSS_PATH.exists() else 0
            m2 = ACCENT_PATH.stat().st_mtime if ACCENT_PATH.exists() else 0
            mtime = max(m1, m2)
        except OSError:
            return
        if mtime != self.palette_mtime:
            self.palette_mtime = mtime
            self.state.palette = load_palette()
            self.state.refresh_palette_mode()
            self.renderer.clear_cache()
            self.last_rendered_svg = [None] * KEY_COUNT
            self.dirty_event.set()

    def current_page(self):
        pages = self.config.get("pages", [])
        if not pages:
            return {"name": "HaDE", "keys": []}
        return pages[self.page_index % len(pages)]

    def build_key_svg(self, idx):
        page = self.current_page()
        keys = page.get("keys", [])
        spec = keys[idx] if idx < len(keys) else {}
        if not spec:
            return self.renderer.build_svg(self.state.palette)

        pal = self.state.palette
        pressed = self.pressed_keys[idx]
        widget = spec.get("widget", "")
        title = spec.get("label", "")
        icon = spec.get("icon", "")
        accent = spec.get("accent", "")
        danger = bool(spec.get("danger", False))
        active = False
        dot = False
        value = ""
        subtitle = ""
        progress = None

        with self.state.lock:
            active_ws = self.state.active_ws
            occupied_ws = set(self.state.occupied_ws)
            vol = self.state.volume
            muted = self.state.muted
            mic_muted = self.state.mic_muted
            media_status = self.state.media_status
            pal_mode = self.state.palette_mode
            cap_mode = self.state.capture_mode
            rec_active = self.state.recording_active
            is_float = self.state.active_floating
            is_full = self.state.active_fullscreen
            is_scratch = self.state.scratchpad_open
            cpu = self.state.cpu_pct
            ram = self.state.ram_pct
            ai_providers = list(self.state.ai_providers)
            ai_idx = self.state.ai_index

        if widget == "workspace":
            ws_id = int(spec.get("workspace", 1))
            value = str(ws_id)
            title = spec.get("label", "WS")
            active = (ws_id == active_ws)
            dot = (ws_id in occupied_ws)
        elif widget == "floating":
            icon = "float"
            title = title or "FLOAT"
            active = is_float
        elif widget == "fullscreen":
            icon = "fullscreen"
            title = title or "FULL"
            active = is_full
        elif widget == "scratchpad":
            icon = "scratchpad"
            title = title or "SCRATCH"
            active = is_scratch
        elif widget == "clock":
            now = datetime.now()
            value = now.strftime("%H:%M")
            subtitle = now.strftime("%m/%d %a")
        elif widget == "volume":
            if muted:
                icon = "vol_mute"
                title = "MUTE"
                danger = True
                active = True
            else:
                value = f"{vol}%"
                title = "VOL"
                progress = vol
        elif widget == "mic":
            icon = "mic_off" if mic_muted else "mic"
            title = "MIC OFF" if mic_muted else "MIC ON"
            danger = mic_muted
            active = mic_muted
        elif widget == "media_play":
            icon = "pause" if media_status == "Playing" else "play"
            title = "PAUSE" if media_status == "Playing" else "PLAY"
            active = (media_status == "Playing")
        elif widget == "screenshot":
            icon = "camera"
            title = "SHOT ON" if cap_mode == "screenshot" else (title or "SHOT")
            active = (cap_mode == "screenshot")
        elif widget == "record":
            icon = "record"
            if rec_active:
                title = "REC ON"
                danger = True
                active = True
            elif cap_mode == "record":
                title = "REC..."
                active = True
            else:
                title = title or "REC"
        elif widget == "palette_cycle":
            icon = "palette"
            title = pal_mode.upper()
            active = True
        elif widget == "palette_preset":
            preset = spec.get("preset", "auto")
            icon = "palette"
            title = spec.get("label", preset.upper())
            active = (pal_mode == preset)
        elif widget == "cpu":
            title = "CPU"
            value = f"{cpu}%"
            progress = cpu
            danger = cpu >= 85
        elif widget == "ram":
            title = "RAM"
            value = f"{ram}%"
            progress = ram
            danger = ram >= 85
        elif widget == "ai_quota":
            if ai_providers:
                cur = ai_providers[ai_idx % len(ai_providers)]
                title = cur["short"]
                value = f"{cur['used']}%"
                progress = cur["used"]
                danger = cur["used"] >= 85
            else:
                icon = "ai"
                title = "AI HUD"
        elif widget == "page_next":
            pages = self.config.get("pages", [])
            icon = "arrow_right"
            title = title or f"{self.page_index + 1}/{max(1, len(pages))}"
        elif widget == "page_prev":
            pages = self.config.get("pages", [])
            icon = "arrow_left"
            title = title or f"{self.page_index + 1}/{max(1, len(pages))}"
        elif widget == "brightness":
            title = f"BR {self.brightness}%"

        return self.renderer.build_svg(
            pal,
            title=title,
            value=value,
            subtitle=subtitle,
            icon=icon,
            active=active,
            pressed=pressed,
            accent_override=accent,
            progress=progress,
            dot=dot,
            danger=danger,
        )

    def render_dirty_keys(self):
        to_render = []
        for idx in range(KEY_COUNT):
            svg = self.build_key_svg(idx)
            if svg != self.last_rendered_svg[idx]:
                to_render.append((idx, svg))
        if not to_render:
            return

        def _job(item):
            idx, svg = item
            try:
                jpeg = self.renderer.svg_to_jpeg(svg)
                if self.deck.set_key_image(idx, jpeg):
                    self.last_rendered_svg[idx] = svg
            except Exception as exc:
                print(f"[streamdeck] render key {idx} failed: {exc}", file=sys.stderr, flush=True)

        list(self.renderer.pool.map(_job, to_render))

    def execute_action(self, action):
        if not action:
            return
        atype = action.get("type", "")
        env = get_runtime_env()

        if atype == "page_next":
            pages = self.config.get("pages", [])
            if pages:
                self.page_index = (self.page_index + 1) % len(pages)
                self.last_rendered_svg = [None] * KEY_COUNT
                self.dirty_event.set()
        elif atype == "page_prev":
            pages = self.config.get("pages", [])
            if pages:
                self.page_index = (self.page_index - 1) % len(pages)
                self.last_rendered_svg = [None] * KEY_COUNT
                self.dirty_event.set()
        elif atype == "page_set":
            pages = self.config.get("pages", [])
            if pages:
                self.page_index = int(action.get("page", 0)) % len(pages)
                self.last_rendered_svg = [None] * KEY_COUNT
                self.dirty_event.set()
        elif atype == "brightness":
            delta = int(action.get("delta", 0))
            self.brightness = max(10, min(100, self.brightness + delta))
            self.deck.set_brightness(self.brightness)
            self.dirty_event.set()
        elif atype == "qs_ipc":
            target = action.get("target", "")
            if "{screen}" in target:
                with self.state.lock:
                    scr = self.state.focused_monitor or "HDMI-A-1"
                target = target.replace("{screen}", scr)
            method = action.get("method", "")
            args = [str(a) for a in action.get("args", [])]
            cmd = ["qs", "ipc", "--config", "main", "call", target, method, *args]
            subprocess.Popen(cmd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if target == "capture":
                threading.Timer(0.18, self._refresh_capture).start()
                threading.Timer(0.60, self._refresh_capture).start()
        elif atype == "palette_cycle":
            modes = ["auto", "pink", "blue", "green"]
            with self.state.lock:
                cur = self.state.palette_mode
            nxt = modes[(modes.index(cur) + 1) % len(modes)] if cur in modes else "auto"
            with self.state.lock:
                self.state.palette_mode = nxt
            subprocess.Popen(
                ["qs", "ipc", "--config", "main", "call", "palette", "select", nxt],
                env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            self.dirty_event.set()
        elif atype == "hyprctl":
            args = [str(a) for a in action.get("args", [])]
            subprocess.Popen(
                ["hyprctl", *args],
                env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        elif atype == "mpris":
            method = action.get("method", "PlayPause")
            mpris_call(method)
            threading.Timer(0.15, self._refresh_audio_media).start()
        elif atype == "ai_cycle":
            with self.state.lock:
                if self.state.ai_providers:
                    self.state.ai_index = (self.state.ai_index + 1) % len(self.state.ai_providers)
            self.dirty_event.set()
            threading.Thread(target=self._refresh_ai_and_mark, daemon=True).start()
        elif atype == "shell":
            cmd = action.get("cmd", "")
            if cmd:
                subprocess.Popen(
                    ["bash", "-lc", cmd],
                    env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                )
                if "wpctl" in cmd or "playerctl" in cmd:
                    threading.Timer(0.12, self._refresh_audio_media).start()

    def _refresh_capture(self):
        self.state.refresh_capture()
        self.dirty_event.set()

    def _refresh_audio_media(self):
        self.state.refresh_audio()
        self.state.refresh_media()
        self.dirty_event.set()

    def _refresh_ai_and_mark(self):
        self.state.refresh_ai_usage()
        self.dirty_event.set()

    def hyprland_socket_loop(self):
        while not self.stop_event.is_set():
            env = get_runtime_env()
            sig = env.get("HYPRLAND_INSTANCE_SIGNATURE")
            rt = env.get("XDG_RUNTIME_DIR")
            if not sig or not rt:
                time.sleep(2.0)
                continue
            sock_path = f"{rt}/hypr/{sig}/.socket2.sock"
            try:
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                    s.settimeout(2.0)
                    s.connect(sock_path)
                    buf = ""
                    while not self.stop_event.is_set():
                        try:
                            chunk = s.recv(4096)
                            if not chunk:
                                break
                            buf += chunk.decode("utf-8", errors="ignore")
                            while "\n" in buf:
                                line, buf = buf.split("\n", 1)
                                if line.startswith(("workspace>>", "focusedmon>>", "moveworkspace>>", "openwindow>>", "closewindow>>", "activewindow>>", "changefloatingmode>>", "fullscreen>>", "activespecial>>")):
                                    self.state.refresh_hyprland()
                                    self.dirty_event.set()
                        except socket.timeout:
                            continue
            except OSError:
                time.sleep(2.0)

    def telemetry_loop(self):
        tick = 0
        while not self.stop_event.is_set():
            self.load_config()
            self.check_palette()
            if tick % 2 == 0:
                self.state.refresh_audio()
                self.state.refresh_media()
                self.state.refresh_capture()
                self.dirty_event.set()
            if tick % 4 == 0:
                self.state.refresh_sys()
                self.dirty_event.set()
            if tick % 20 == 0:
                self.state.refresh_hyprland()
                self.state.refresh_palette_mode()
                self.dirty_event.set()
            if tick % 240 == 0:
                threading.Thread(target=self._refresh_ai_and_mark, daemon=True).start()
            tick += 1
            self.stop_event.wait(0.5)

    def handle_key_states(self, states):
        now = time.monotonic()
        page = self.current_page()
        keys = page.get("keys", [])

        for i in range(KEY_COUNT):
            was = self.pressed_keys[i]
            is_now = states[i]
            spec = keys[i] if i < len(keys) else {}

            if is_now and not was:
                self.pressed_keys[i] = True
                self.press_times[i] = now
                self.long_fired[i] = False
                self.dirty_event.set()
                if "long_action" not in spec:
                    self.execute_action(spec.get("action"))
            elif not is_now and was:
                self.pressed_keys[i] = False
                self.dirty_event.set()
                if "long_action" in spec and not self.long_fired[i]:
                    self.execute_action(spec.get("action"))

    def check_long_presses(self):
        now = time.monotonic()
        page = self.current_page()
        keys = page.get("keys", [])
        for i in range(KEY_COUNT):
            if self.pressed_keys[i] and not self.long_fired[i]:
                spec = keys[i] if i < len(keys) else {}
                if "long_action" in spec and (now - self.press_times[i]) >= LONG_PRESS_SEC:
                    self.long_fired[i] = True
                    self.execute_action(spec.get("long_action"))

    def run(self):
        self.state.refresh_hyprland()
        self.state.refresh_audio()
        self.state.refresh_media()
        self.state.refresh_sys()
        self.state.refresh_palette_mode()

        threading.Thread(target=self.hyprland_socket_loop, daemon=True).start()
        threading.Thread(target=self.telemetry_loop, daemon=True).start()

        while not self.stop_event.is_set():
            if not self.deck.open():
                self.stop_event.wait(2.0)
                continue

            print(f"[streamdeck] connected: {self.deck.path}", flush=True)
            self.deck.set_brightness(self.brightness)
            self.last_rendered_svg = [None] * KEY_COUNT
            self.dirty_event.set()

            while not self.stop_event.is_set():
                if self.dirty_event.is_set():
                    self.dirty_event.clear()
                    self.render_dirty_keys()

                states = self.deck.read_keys(timeout=0.08)
                if states is None:
                    print("[streamdeck] disconnected, waiting to reconnect...", flush=True)
                    break
                if states:
                    self.handle_key_states(states)
                self.check_long_presses()

            self.deck.close()

        self.deck.set_brightness(0)
        self.deck.close()


def main():
    daemon = StreamDeckDaemon()

    def _sig(_signum, _frame):
        daemon.stop_event.set()

    signal.signal(signal.SIGTERM, _sig)
    signal.signal(signal.SIGINT, _sig)
    daemon.run()


if __name__ == "__main__":
    main()
