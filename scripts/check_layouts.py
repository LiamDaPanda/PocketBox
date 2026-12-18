"""Check the JSON layouts on common iPhone screens: on screen, no overlaps, clear of the camera cutout and home bar,
and every button at least 36 pt so it is easy to hit.

    python scripts/check_layouts.py [--png FOLDER]   (--png needs Pillow)
"""
import json, math, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "PocketBox" / "Layouts"
# name: width, height, bottom inset, cutout depth, cutout length (centred on the short side)
PHONES = {
    "SE": (667, 375, 0, 0, 0), "12": (844, 390, 21, 33, 211), "13": (844, 390, 21, 33, 162), "14": (844, 390, 21, 33, 162),
    "15": (852, 393, 21, 48, 126), "16ProMax": (956, 440, 21, 51, 126),
}


def frame(c, w, h, inset):  # same maths as makeState in PocketBoxLayouts.swift
    s = min(max(h / 390, 0.9), 1.3)
    e = {k: c[k] * s for k in ("left", "right", "top", "bottom") if k in c}
    if "bottom" in e:
        e["bottom"] += inset
    cw = (c["d"] if "d" in c else c["w"]) * s if "d" in c or "w" in c else w - e.get("left", 0) - e.get("right", 0)
    ch = (c["d"] if "d" in c else c["h"]) * s if "d" in c or "h" in c else h - e.get("top", 0) - e.get("bottom", 0)
    return e.get("left", w - e.get("right", 0) - cw), e.get("top", h - e.get("bottom", 0) - ch), cw, ch


def overlap(a, b, round_a, round_b):
    if round_a and round_b:
        return math.dist((a[0] + a[2] / 2, a[1] + a[3] / 2), (b[0] + b[2] / 2, b[1] + b[3] / 2)) < (a[2] + b[2]) / 2
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


bad = 0
for path in sorted(ROOT.glob("*.layout.json")):
    controls = json.loads(path.read_text(encoding="utf-8"))["controls"]
    for phone, (w, h, inset, depth, length) in PHONES.items():
        items = [(c, frame(c, w, h, inset)) for c in controls]
        buttons = [(c, f) for c, f in items if not c["cmd"].endswith("SPAD")]
        problems = []
        for c, (x, y, cw, ch) in items:
            if min(c.get("d", c.get("w", 99)), c.get("d", c.get("h", 99))) < 36:
                problems.append(f"{c['cmd']} is smaller than 36 pt")
            if x < 0 or y < 0 or x + cw > w + .5 or y + ch > h - inset + .5:
                problems.append(f"{c['cmd']} leaves the usable screen")
        for i, (c, f) in enumerate(buttons):
            for cut in ((0, (h - length) / 2, depth, length), (w - depth, (h - length) / 2, depth, length)):
                if depth and overlap(f, cut, False, False):
                    problems.append(f"{c['cmd']} is under the camera cutout")
            for c2, f2 in buttons[i + 1:]:
                if overlap(f, f2, "d" in c, "d" in c2):
                    problems.append(f"{c['cmd']} overlaps {c2['cmd']}")
        bad += len(problems)
        print(f"{path.name} on {phone}:", "; ".join(problems) or "ok")
        if "--png" in sys.argv:
            from PIL import Image, ImageDraw
            im = Image.new("RGB", (w, h), "#000"); d = ImageDraw.Draw(im)
            vw = h * 16 / 9
            d.rectangle([(w - vw) / 2, 0, (w + vw) / 2, h], fill="#2b3340")
            if depth: d.rounded_rectangle([0, (h - length) / 2, depth, (h + length) / 2], 12, fill="#700")
            for c, (x, y, cw, ch) in items:
                box = [x, y, x + cw, y + ch]
                if "d" in c: d.ellipse(box, outline="#fff", width=2)
                else: d.rounded_rectangle(box, 12, outline="#567" if c["cmd"].endswith("SPAD") else "#fff", width=2)
                d.text((x + cw / 2, y + ch / 2), c["label"].replace("|", "\n").replace("⚡", "T"), anchor="mm", fill="#fff", align="center")
            im.save(Path(sys.argv[sys.argv.index("--png") + 1]) / f"{path.stem}-{phone}.png")
sys.exit(1 if bad else 0)
