#!/usr/bin/env python3
"""Generates the app icons for every platform from one master PNG.

    python3 tool/make_icons.py [assets/icon/source/wordterm-gui.png]

Needs Pillow (pip install pillow). Writes:
  assets/icon/app_icon.png                     in-app image and Linux window icon
  android/.../res/mipmap-*/                    launcher icons (legacy + adaptive layers)
  ios/Runner/Assets.xcassets/AppIcon.appiconset   every size listed in its Contents.json (opaque, full artwork)
  macos/Runner/Assets.xcassets/AppIcon.appiconset
  linux/packaging/icons/<size>.png             for the desktop entry
  windows/runner/resources/app_icon.ico        only if a windows/ project exists
The master may have a black (or transparent) background outside its rounded corners.
"""
import json
import os
import sys
from collections import deque

from PIL import Image, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "assets/icon/source/wordterm-gui.png")


def path(*p):
    return os.path.join(ROOT, *p)


def save(img, rel):
    full = path(rel)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    img.save(full, optimize=True)


def with_alpha(src):
    """The master with everything outside the rounded rectangle made transparent."""
    rgba = src.convert("RGBA")
    if rgba.getchannel("A").getextrema()[0] < 250:
        return rgba  # already has real transparency
    w, h = rgba.size
    px = rgba.load()

    def dark(x, y):
        r, g, b, _ = px[x, y]
        return max(r, g, b) < 48

    outside = bytearray(w * h)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if dark(x, y) and not outside[y * w + x]:
                outside[y * w + x] = 1
                q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if dark(x, y) and not outside[y * w + x]:
                outside[y * w + x] = 1
                q.append((x, y))
    while q:
        x, y = q.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not outside[ny * w + nx] and dark(nx, ny):
                outside[ny * w + nx] = 1
                q.append((nx, ny))
    mask = Image.new("L", (w, h), 255)
    mask.putdata([0 if o else 255 for o in outside])
    mask = mask.filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(1.1))  # drop the dark fringe, soften
    rgba.putalpha(mask)
    return rgba


def corner_inset(art):
    """Pixels to cut from each side so no transparent corner remains."""
    a = art.getchannel("A")
    w, h = art.size
    bbox = a.point(lambda v: 255 if v > 128 else 0).getbbox()
    row = bbox[1] + 1
    first = next(x for x in range(w) if a.getpixel((x, row)) > 128)
    radius = max(first - bbox[0], 1)
    return int(0.293 * radius) + bbox[0] + 6


def sized(img, px):
    return img.resize((px, px), Image.LANCZOS)


def flattened(art, filler, px):
    """The whole artwork on an opaque square. The slivers outside its rounded corners
    (iOS shows a little of them) are filled with a blurred copy of the artwork's colours."""
    base = sized(filler, px).filter(ImageFilter.GaussianBlur(px * 0.05)).convert("RGBA")
    top = sized(art, px)
    base.paste(top, (0, 0), top)
    return base.convert("RGB")


def on_canvas(art, canvas, scale):
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    inner = sized(art, round(canvas * scale))
    off = (canvas - inner.width) // 2
    out.paste(inner, (off, off), inner)
    return out


master = Image.open(SRC)
art = with_alpha(master)
inset = corner_inset(art)
square = art.crop((inset, inset, art.width - inset, art.height - inset)).convert("RGB")  # opaque, corner-free
print(f"master {master.size}, corner inset {inset}px")

# ---- in-app image, Linux ----
save(sized(art, 512), "assets/icon/app_icon.png")
for s in (48, 128, 256, 512):
    save(sized(art, s), f"linux/packaging/icons/{s}.png")

# ---- Android: launcher icons ----
densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for d, f in densities.items():
    res = f"android/app/src/main/res/mipmap-{d}"
    save(sized(art, round(48 * f)), f"{res}/ic_launcher.png")  # legacy
    layer = round(108 * f)  # adaptive icon layers are 108dp
    bg = sized(square, layer).filter(ImageFilter.GaussianBlur(layer * 0.06))
    save(bg, f"{res}/ic_launcher_background.png")
    save(on_canvas(art, layer, 0.60), f"{res}/ic_launcher_foreground.png")
xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
os.makedirs(path("android/app/src/main/res/mipmap-anydpi-v26"), exist_ok=True)
with open(path("android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml"), "w") as fh:
    fh.write(xml)

# ---- iOS: every size in Contents.json, opaque (the system rounds the corners) ----
ios = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
with open(path(ios, "Contents.json")) as fh:
    for e in json.load(fh)["images"]:
        base = float(e["size"].split("x")[0])
        px = round(base * int(e["scale"].rstrip("x")))
        save(flattened(art, square, px), f"{ios}/{e['filename']}")

# ---- macOS: rounded icon with the usual margin (content 824 of 1024) ----
mac = "macos/Runner/Assets.xcassets/AppIcon.appiconset"
with open(path(mac, "Contents.json")) as fh:
    for e in json.load(fh)["images"]:
        px = round(float(e["size"].split("x")[0]) * int(e["scale"].rstrip("x")))
        save(on_canvas(art, px, 824 / 1024), f"{mac}/{e['filename']}")

# ---- Windows (only if the project has a windows/ folder: flutter create --platforms=windows .) ----
if os.path.isdir(path("windows/runner/resources")):
    art.save(path("windows/runner/resources/app_icon.ico"),
             sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print("windows icon written")

print("done")
