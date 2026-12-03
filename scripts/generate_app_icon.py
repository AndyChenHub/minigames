#!/usr/bin/env python3
"""Generates a crisp 1024x1024 retro-modern Wanted! Minigames app icon
for both Xcode Assets.xcassets and GitHub Pages / AltStore source.json."""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter


def build_icon(size: int = 1024) -> Image.Image:
    img = Image.new("RGBA", (size, size), (14, 16, 30, 255))
    draw = ImageDraw.Draw(img)

    # Rich warm Wanted-poster gold-to-amber vertical gradient
    for y in range(size):
        t = y / (size - 1)
        r = int(252 * (1 - t) + 216 * t)
        g = int(196 * (1 - t) + 106 * t)
        b = int(58 * (1 - t) + 28 * t)
        draw.line([(0, y), (size, y)], fill=(r, g, b, 255))

    # Subtle radial spotlight glow in center
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow)
    for radius, alpha in [(440, 28), (360, 42), (270, 58)]:
        box = [size // 2 - radius, size // 2 - radius, size // 2 + radius, size // 2 + radius]
        gdraw.ellipse(box, fill=(255, 248, 195, alpha))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=40))
    img = Image.alpha_composite(img, glow)
    draw = ImageDraw.Draw(img)

    # Deep arcade frame border
    pad = 72
    draw.rounded_rectangle(
        [pad, pad, size - pad, size - pad],
        radius=160,
        outline=(44, 22, 8, 255),
        width=26,
    )

    # Dark inner stage spotlight circle (nod to Wanted! DS dark crowd screen)
    cx, cy = size // 2, size // 2 + 24
    stage_r = 322
    draw.ellipse(
        [cx - stage_r, cy - stage_r, cx + stage_r, cy + stage_r],
        fill=(18, 20, 34, 255),
        outline=(44, 22, 8, 255),
        width=22,
    )

    # Inner golden crosshair / spotlight target ring
    ring_r = 278
    draw.ellipse(
        [cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r],
        outline=(255, 208, 66, 220),
        width=10,
    )

    # Stylized playful emerald-cap arcade hero silhouette in the center
    outline = (14, 16, 26, 255)
    skin = (255, 214, 178, 255)
    green = (34, 192, 92, 255)
    green_dark = (18, 134, 58, 255)

    # Ears
    draw.ellipse([cx - 186, cy - 12, cx - 122, cy + 68], fill=skin, outline=outline, width=12)
    draw.ellipse([cx + 122, cy - 12, cx + 186, cy + 68], fill=skin, outline=outline, width=12)

    # Head oval
    draw.ellipse([cx - 152, cy - 120, cx + 152, cy + 190], fill=skin, outline=outline, width=14)

    # Cap dome & brim
    draw.pieslice([cx - 166, cy - 210, cx + 166, cy + 20], start=180, end=360, fill=green, outline=outline, width=14)
    draw.rounded_rectangle([cx - 184, cy - 110, cx + 184, cy - 64], radius=24, fill=green_dark, outline=outline, width=12)

    # White star emblem on cap
    draw.ellipse([cx - 46, cy - 188, cx + 46, cy - 108], fill=(255, 255, 255, 255), outline=outline, width=10)
    draw.ellipse([cx - 20, cy - 166, cx + 20, cy - 130], fill=green)

    # Eyes
    for ex in (cx - 62, cx + 62):
        draw.ellipse([ex - 28, cy - 42, ex + 28, cy + 32], fill=(255, 255, 255, 255), outline=outline, width=10)
        draw.ellipse([ex - 14, cy - 22, ex + 14, cy + 18], fill=outline)
        draw.ellipse([ex - 6, cy - 16, ex + 6, cy - 4], fill=(255, 255, 255, 255))

    # Big cheerful nose
    draw.ellipse([cx - 42, cy + 14, cx + 42, cy + 82], fill=skin, outline=outline, width=10)

    # Iconic mustache
    draw.pieslice([cx - 110, cy + 56, cx + 110, cy + 146], start=0, end=180, fill=(52, 32, 18, 255), outline=outline, width=10)
    draw.ellipse([cx - 42, cy + 14, cx + 42, cy + 82], fill=skin, outline=outline, width=10)

    # Corner star studs on poster frame
    for sx, sy in [(152, 152), (size - 152, 152), (152, size - 152), (size - 152, size - 152)]:
        draw.ellipse([sx - 28, sy - 28, sx + 28, sy + 28], fill=(44, 22, 8, 255))
        draw.ellipse([sx - 14, sy - 14, sx + 14, sy + 14], fill=(255, 232, 130, 255))

    # Top "WANTED" accent pill dots
    for dx in (-110, -55, 0, 55, 110):
        draw.ellipse([cx + dx - 14, 132, cx + dx + 14, 160], fill=(44, 22, 8, 255))

    # Flatten onto opaque RGB (Apple requires non-transparent PNG for AppIcon!)
    rgb = Image.new("RGB", (size, size), (240, 170, 44))
    rgb.paste(img, mask=img.split()[3])
    return rgb


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    icon = build_icon(1024)

    xcode_icon_path = root / "Sources" / "App" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
    docs_icon_path = root / "docs" / "icon.png"

    xcode_icon_path.parent.mkdir(parents=True, exist_ok=True)
    docs_icon_path.parent.mkdir(parents=True, exist_ok=True)

    icon.save(xcode_icon_path, format="PNG", optimize=True)
    icon.save(docs_icon_path, format="PNG", optimize=True)
    print(f"Generated 1024x1024 app icons:\n - {xcode_icon_path}\n - {docs_icon_path}")


if __name__ == "__main__":
    main()
