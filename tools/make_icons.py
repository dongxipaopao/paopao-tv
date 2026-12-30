#!/usr/bin/env python3
"""Builds the tvOS asset catalogue (layered App Icon, App Store icon, Top Shelf) from the 1024 mark."""
import json, os
from PIL import Image, ImageDraw, ImageFilter

ROOT = "Assets.xcassets"
APP = os.path.join(ROOT, "App Icon & Top Shelf Image.brandassets")
INFO = {"author": "xcode", "version": 1}


def gradient(w, h):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)], fill=(int(18 + (6 - 18) * t), int(22 + (8 - 22) * t), int(34 + (12 - 34) * t), 255))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([w * 0.05, 0, w * 0.95, h * 0.95], fill=(90, 140, 255, 70))
    return Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(int(w * 0.14))))


def triangle(w, h):
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy, r = w * 0.52, h * 0.5, h * 0.235
    d.polygon([(cx - r * 0.72, cy - r * 0.95), (cx - r * 0.72, cy + r * 0.95), (cx + r * 1.05, cy)], fill=(245, 245, 247, 255))
    return layer.filter(ImageFilter.SMOOTH)


def composite(w, h):
    out = Image.alpha_composite(gradient(w, h), triangle(w, h))
    ImageDraw.Draw(out).ellipse([w * 0.03, h * 0.06, w * 0.97, h * 0.94], outline=(255, 255, 255, 22), width=max(2, int(h * 0.006)))
    return out


def write(path, obj):
    with open(path, "w") as f:
        f.write(json.dumps(obj, indent=2) + "\n")


def main():
    import shutil
    for stale in ["App Icon - App Store.imagestack"]:
        d = os.path.join(APP, stale)
        if os.path.isdir(d):
            shutil.rmtree(d)
    for sub in ["App Icon.imagestack",
                "Top Shelf Image.imageset", "Top Shelf Image Wide.imageset"]:
        os.makedirs(os.path.join(APP, sub), exist_ok=True)

    # tvOS icon layers are 400x240 at 1x (800x480 at 2x). A 4000x2400 canvas makes
    # actool drop the whole stack ("none have applicable content").
    for suffix, (w, h) in {"": (400, 240), "@2x": (800, 480)}.items():
        gradient(w, h).save(os.path.join(APP, "App Icon.imagestack", "Back%s.png" % suffix))
        triangle(w, h).save(os.path.join(APP, "App Icon.imagestack", "Front%s.png" % suffix))
    # Top Shelf images must be fully opaque bitmaps.
    composite(1920, 720).convert("RGB").save(os.path.join(APP, "Top Shelf Image.imageset", "TopShelf.png"))
    composite(2320, 720).convert("RGB").save(os.path.join(APP, "Top Shelf Image Wide.imageset", "TopShelfWide.png"))

    write(os.path.join(ROOT, "Contents.json"), {"info": INFO})
    write(os.path.join(APP, "Contents.json"), {"assets": [
        {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
        {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"},
        {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"}],
        "info": INFO})
    write(os.path.join(APP, "App Icon.imagestack", "Contents.json"),
          {"layers": [{"filename": "Back.png", "idiom": "tv", "scale": "1x"},
                      {"filename": "Back@2x.png", "idiom": "tv", "scale": "2x"},
                      {"filename": "Front.png", "idiom": "tv", "scale": "1x"},
                      {"filename": "Front@2x.png", "idiom": "tv", "scale": "2x"}], "info": INFO})
    write(os.path.join(APP, "Top Shelf Image.imageset", "Contents.json"),
          {"images": [{"filename": "TopShelf.png", "idiom": "tv", "scale": "1x"}], "info": INFO})
    write(os.path.join(APP, "Top Shelf Image Wide.imageset", "Contents.json"),
          {"images": [{"filename": "TopShelfWide.png", "idiom": "tv", "scale": "1x"}], "info": INFO})
    print("asset catalogue written")


if __name__ == "__main__":
    main()
