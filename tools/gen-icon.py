#!/usr/bin/env python3
"""App icon + launch logo + color assets for a stamped iOS app.

Usage:
  gen-icon.py [app_dir]                      generate from app.json brand (gradient + glyph)
  gen-icon.py [app_dir] --source icon.png    use your own art (any size >= 1024, squared and flattened)

Writes into ios/App/Resources/Assets.xcassets:
  AppIcon.appiconset/AppIcon-1024.png   1024x1024 RGB, no alpha (App Store rejects alpha in the icon)
  LaunchLogo.imageset/LaunchLogo.png    the glyph on transparent, for the launch screen
  AccentColor.colorset, LaunchBackground.colorset from brand.color / brand.background
Never use an em dash (U+2014) in this file.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/System/Library/Fonts/SFNSRounded.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/Library/Fonts/Arial Bold.ttf",
]


def hex_rgb(h: str) -> tuple:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def font(size: int) -> ImageFont.FreeTypeFont:
    for f in FONT_CANDIDATES:
        if Path(f).exists():
            return ImageFont.truetype(f, size)
    return ImageFont.load_default(size=size)


def mix(a: tuple, b: tuple, t: float) -> tuple:
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient_icon(color: tuple, bg: tuple, glyph: str, size: int = 1024) -> Image.Image:
    img = Image.new("RGB", (size, size), bg)
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = min(1.0, (x + y) / (2 * size) * 1.15)
            px[x, y] = mix(color, bg, t)
    d = ImageDraw.Draw(img)
    # soft ring for depth
    d.ellipse([size * 0.16, size * 0.16, size * 0.84, size * 0.84], outline=mix(color, (255, 255, 255), 0.35), width=int(size * 0.02))
    f = font(int(size * 0.46))
    d.text((size / 2, size / 2 + size * 0.01), glyph, font=f, fill=(255, 255, 255), anchor="mm")
    return img


def launch_logo(color: tuple, glyph: str, size: int = 600) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([0, 0, size - 1, size - 1], fill=color + (255,))
    d.text((size / 2, size / 2), glyph, font=font(int(size * 0.5)), fill=(255, 255, 255, 255), anchor="mm")
    return img


def colorset(rgb: tuple) -> dict:
    comps = {k: f"{v / 255:.3f}" for k, v in zip(("red", "green", "blue"), rgb)}
    return {"colors": [{"color": {"color-space": "srgb", "components": {**comps, "alpha": "1.000"}}, "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1}}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("app_dir", nargs="?", default=".")
    ap.add_argument("--source")
    a = ap.parse_args()
    app = Path(a.app_dir).resolve()
    cfg = json.loads((app / "app.json").read_text())
    brand = cfg["brand"]
    color, bg = hex_rgb(brand["color"]), hex_rgb(brand["background"])
    glyph = (brand.get("glyph") or cfg["name"][:1]).strip()[:2] or "A"
    assets = app / "ios" / "App" / "Resources" / "Assets.xcassets"

    if a.source:
        src = Image.open(a.source).convert("RGBA")
        side = min(src.size)
        src = src.crop(((src.width - side) // 2, (src.height - side) // 2, (src.width + side) // 2, (src.height + side) // 2))
        flat = Image.new("RGB", src.size, bg)
        flat.paste(src, mask=src.split()[3])
        icon = flat.resize((1024, 1024), Image.LANCZOS)
    else:
        icon = gradient_icon(color, bg, glyph)
    assert icon.mode == "RGB" and icon.size == (1024, 1024)
    (assets / "AppIcon.appiconset").mkdir(parents=True, exist_ok=True)
    icon.save(assets / "AppIcon.appiconset" / "AppIcon-1024.png", optimize=True)
    (assets / "LaunchLogo.imageset").mkdir(parents=True, exist_ok=True)
    launch_logo(color, glyph).save(assets / "LaunchLogo.imageset" / "LaunchLogo.png", optimize=True)
    for name, rgb in (("AccentColor", color), ("LaunchBackground", bg)):
        (assets / f"{name}.colorset").mkdir(parents=True, exist_ok=True)
        (assets / f"{name}.colorset" / "Contents.json").write_text(json.dumps(colorset(rgb), indent=2) + "\n")
    # a copy for the web/site and the App Store listing
    (app / "appstore").mkdir(exist_ok=True)
    icon.save(app / "appstore" / "icon-1024.png")
    print(f"icon written ({'source' if a.source else 'generated'}), glyph={glyph!r}")


if __name__ == "__main__":
    main()
