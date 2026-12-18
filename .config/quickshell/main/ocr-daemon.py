#!/usr/bin/env python3
"""Persistent local OCR daemon (YomiToku) over a Unix domain socket."""
import json
import logging
import os
import signal
import socket
import sys
from pathlib import Path

logging.getLogger().setLevel(logging.ERROR)

RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
SOCK_PATH = RUNTIME_DIR / "hade-ocr.sock"


def _join_line_words(words):
    out = []
    for w in words:
        t = w["text"]
        if not out:
            out.append(t)
        else:
            prev = out[-1]
            if prev and t and prev[-1].isascii() and prev[-1].isalnum() and t[0].isascii() and t[0].isalnum():
                out.append(" " + t)
            else:
                out.append(t)
    return "".join(out)


def extract_text(engine, img_path: str) -> str:
    import cv2

    cv_img = cv2.imread(img_path)
    if cv_img is None:
        raise FileNotFoundError(f"Could not read image: {img_path}")

    res, _ = engine(cv_img)
    if not res or not getattr(res, "words", None):
        return ""

    items = []
    for w in res.words:
        pts = w.points
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        items.append({
            "text": w.content,
            "x": min(xs),
            "y": sum(ys) / len(ys),
            "h": max(1.0, max(ys) - min(ys)),
        })

    items.sort(key=lambda d: (d["y"], d["x"]))
    lines = []
    for item in items:
        placed = False
        for line in lines:
            tol = max(line["h"], item["h"]) * 0.55
            if abs(item["y"] - line["y"]) <= tol:
                line["words"].append(item)
                line["y"] = sum(w["y"] for w in line["words"]) / len(line["words"])
                line["h"] = max(line["h"], item["h"])
                placed = True
                break
        if not placed:
            lines.append({"y": item["y"], "h": item["h"], "words": [item]})

    lines.sort(key=lambda l: l["y"])
    out_lines = []
    for line in lines:
        line["words"].sort(key=lambda w: w["x"])
        out_lines.append(_join_line_words(line["words"]))
    return "\n".join(out_lines).strip()


def main():
    from yomitoku import OCR as YomiOCR

    engine = YomiOCR(configs={}, device="cpu")

    if SOCK_PATH.exists():
        SOCK_PATH.unlink()

    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(str(SOCK_PATH))
    os.chmod(SOCK_PATH, 0o600)
    srv.listen(8)
    srv.settimeout(1.0)

    running = True

    def handle_sig(_signum, _frame):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, handle_sig)
    signal.signal(signal.SIGINT, handle_sig)

    try:
        while running:
            try:
                conn, _ = srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break

            with conn:
                conn.settimeout(60.0)
                try:
                    data = b""
                    while b"\n" not in data and len(data) < 65536:
                        chunk = conn.recv(4096)
                        if not chunk:
                            break
                        data += chunk
                    req = json.loads(data.decode("utf-8").strip())
                    if req.get("cmd") == "ping":
                        resp = {"ok": True, "engine": "yomitoku"}
                    else:
                        img_path = req.get("path", "")
                        text = extract_text(engine, img_path)
                        resp = {"ok": True, "text": text, "engine": "yomitoku"}
                except Exception as exc:
                    resp = {"ok": False, "error": str(exc)}
                try:
                    conn.sendall((json.dumps(resp, ensure_ascii=False) + "\n").encode("utf-8"))
                except OSError:
                    pass
    finally:
        srv.close()
        try:
            SOCK_PATH.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    main()
