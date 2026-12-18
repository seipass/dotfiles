#!/usr/bin/env python3
"""Local OCR runner supporting YomiToku and preprocessed Tesseract."""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def clean_jp_spaces(text: str) -> str:
    cjk = r"[\u3000-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uff00-\uffef]"
    prev = None
    while prev != text:
        prev = text
        text = re.sub(rf"({cjk})[ \t]+({cjk})", r"\1\2", text)
    return text.strip()


def run_tesseract(img_path: str) -> str:
    from PIL import Image, ImageOps, ImageStat

    img = Image.open(img_path).convert("L")
    if ImageStat.Stat(img).mean[0] < 128:
        img = ImageOps.invert(img)
    img = img.resize((img.width * 2, img.height * 2), Image.Resampling.LANCZOS)

    tmp_path = ""
    try:
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            tmp_path = tf.name
            img.save(tmp_path)
        raw = subprocess.check_output(
            ["tesseract", tmp_path, "stdout", "-l", "jpn+eng"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=30,
        )
    finally:
        if tmp_path:
            Path(tmp_path).unlink(missing_ok=True)
    return clean_jp_spaces(raw)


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


def run_yomitoku(img_path: str) -> str:
    os.environ.setdefault("HF_HUB_OFFLINE", "0")
    import logging
    logging.getLogger().setLevel(logging.ERROR)

    import cv2
    from yomitoku import OCR as YomiOCR

    cv_img = cv2.imread(img_path)
    if cv_img is None:
        return ""

    engine = YomiOCR(configs={}, device="cpu")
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
    if len(sys.argv) < 3:
        print("Usage: ocr-runner.py <yomitoku|tesseract> <image_path>", file=sys.stderr)
        sys.exit(2)
    engine = sys.argv[1].strip().lower()
    img_path = sys.argv[2]

    if engine == "yomitoku":
        print(run_yomitoku(img_path))
    elif engine == "tesseract":
        print(run_tesseract(img_path))
    else:
        print(f"Unknown OCR engine: {engine}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
