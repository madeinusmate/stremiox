#!/usr/bin/env python3
"""Render iStremio artwork on macOS with Python, Pillow and resvg-py."""
from io import BytesIO
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from resvg_py import svg_to_bytes

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
BRAND = DOCS / "brand"
ASSETS = ROOT / "app/Resources/Assets.xcassets"
TV = ROOT / "app/ResourcesTV/Assets.xcassets"
SHELF = TV / "App Icon & Top Shelf Image.brandassets"
SVG = (BRAND / "istremio.svg").read_text()
INK = "#FFFFFF"
SCREEN = "#000000"
PAPER = "#000000"
FONT = "/Library/Fonts/SF-Pro-Display-Semibold.otf"


def tinted(light=False):
    if not light:
        return SVG
    return (SVG.replace(INK, "INK")
               .replace(SCREEN, INK)
               .replace("INK", SCREEN))


def mark(width, light=False):
    png = svg_to_bytes(svg_string=tinted(light), width=width * 3, skip_system_fonts=True)
    image = Image.open(BytesIO(png)).convert("RGBA")
    return image.resize((width, round(width * image.height / image.width)), Image.Resampling.LANCZOS)


def backdrop(w, h):
    return Image.new("RGBA", (w, h), PAPER)


def center(canvas, image):
    canvas.alpha_composite(image, ((canvas.width - image.width) // 2, (canvas.height - image.height) // 2))


def icon(size, inset=0):
    image = backdrop(1024, 1024)
    center(image, mark(820))
    if inset:
        mask = Image.new("L", image.size)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), 228, fill=255)
        image.putalpha(mask)
        canvas = Image.new("RGBA", image.size)
        center(canvas, image.resize((1024 - 2 * inset,) * 2, Image.Resampling.LANCZOS))
        image = canvas
    return image.resize((size, size), Image.Resampling.LANCZOS)


def lockup(w, h, path, light=False, banner=False):
    image = backdrop(w, h) if banner else Image.new("RGBA", (w, h))
    if light and not banner:
        image = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    size = min(int(w * .148), int(h * .52))
    font = ImageFont.truetype(FONT, size)
    draw = ImageDraw.Draw(image)
    glyph = mark(size, light)
    gap = round(size * .22)
    left, top, right, bottom = draw.textbbox((0, 0), "iStremio", font=font)
    x = (w - glyph.width - gap - (right - left)) // 2
    image.alpha_composite(glyph, (x, (h - glyph.height) // 2))
    draw.text((x + glyph.width + gap - left, (h - bottom - top) // 2), "iStremio",
              fill=SCREEN if light else INK, font=font)
    (image.convert("RGB") if banner else image).save(path)


for catalog in (ASSETS, TV):
    folder = catalog / "AppMark.imageset"
    folder.mkdir(exist_ok=True)
    (folder / "Contents.json").write_text('''{
  "images": [{ "idiom": "universal", "filename": "AppMark.png", "scale": "1x" }],
  "info": { "author": "xcode", "version": 1 }
}
''')
    mark(720).save(folder / "AppMark.png")

icons = ASSETS / "AppIcon.appiconset"
icon(1024).convert("RGB").save(icons / "ios_1024.png")
for size in (16, 32, 128, 256, 512):
    for scale, suffix in ((1, ""), (2, "@2x")):
        icon(size * scale, inset=96).save(icons / f"mac_{size}{suffix}.png")

for w, h, tag in [(400, 240, ""), (1280, 768, " - App Store")]:
    stack = SHELF / f"App Icon{tag}.imagestack"
    backdrop(w, h).convert("RGB").save(stack / f"Back.imagestacklayer/Content.imageset/tv_bg_{w}.png")
    front = Image.new("RGBA", (w, h))
    center(front, mark(round(h * .88)))
    front.save(stack / f"Front.imagestacklayer/Content.imageset/tv_glyph_{w}.png")

lockup(1920, 720, SHELF / "Top Shelf Image.imageset/tv_topshelf.png", banner=True)
lockup(2320, 720, SHELF / "Top Shelf Image Wide.imageset/tv_topshelf_wide.png", banner=True)
lockup(1600, 400, DOCS / "logo-light.png", light=True)
lockup(1600, 400, DOCS / "logo-dark.png")
lockup(1280, 640, BRAND / "social-preview.png", banner=True)
lockup(1600, 400, DOCS / "logo.png", banner=True)
icon(1024, inset=1).save(BRAND / "app-icon.png")
mark(1200).save(BRAND / "istremio.png")
