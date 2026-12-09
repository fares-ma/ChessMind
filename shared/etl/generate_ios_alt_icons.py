#!/usr/bin/env python3
"""Generate 6 alternate iOS AppIcon sets in Assets.xcassets using pure Pillow."""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

ALT_ICONS: list[tuple[str, tuple[int, int, int], tuple[int, int, int]]] = [
    ("AppIconLotus", (0xFF, 0x85, 0x00), (0xFF, 0x4E, 0x00)),
    ("AppIconBlue", (0x0A, 0x84, 0xFF), (0x1D, 0x4E, 0xD8)),
    ("AppIconEmerald", (0x10, 0xB9, 0x81), (0x04, 0x78, 0x57)),
    ("AppIconViolet", (0x8B, 0x5C, 0xF6), (0x6D, 0x28, 0xD9)),
    ("AppIconGold", (0xF5, 0x9E, 0x0B), (0xB4, 0x53, 0x09)),
    ("AppIconCrimson", (0xE1, 0x1D, 0x48), (0x9F, 0x12, 0x39)),
]

SIZES: list[tuple[str, str, str, str, int]] = [
    ("Icon-60@2x.png", "60x60", "iphone", "2x", 120),
    ("Icon-60@3x.png", "60x60", "iphone", "3x", 180),
    ("Icon-76@2x.png", "76x76", "ipad", "2x", 152),
    ("Icon-83.5@2x.png", "83.5x83.5", "ipad", "2x", 167),
    ("Icon-1024.png", "1024x1024", "ios-marketing", "1x", 1024),
]

WHITE = (0xF5, 0xF6, 0xF8, 255)
GOLD = (0xE0, 0xA6, 0x14, 255)
SUBTLE = (255, 255, 255, 20)


def make_gradient(size: int, c1: tuple[int, int, int], c2: tuple[int, int, int]) -> Image.Image:
    base = Image.new("RGBA", (size, size))
    px = base.load()
    denom = max(1, (size - 1) * 2)
    for y in range(size):
        for x in range(size):
            t = (x + y) / denom
            px[x, y] = (
                int(c1[0] * (1.0 - t) + c2[0] * t),
                int(c1[1] * (1.0 - t) + c2[1] * t),
                int(c1[2] * (1.0 - t) + c2[2] * t),
                255,
            )
    return base


def quad_bezier(p0: tuple[float, float], p1: tuple[float, float], p2: tuple[float, float], steps: int = 16):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        pts.append((
            mt * mt * p0[0] + 2 * mt * t * p1[0] + t * t * p2[0],
            mt * mt * p0[1] + 2 * mt * t * p1[1] + t * t * p2[1],
        ))
    return pts


def draw_mark_foreground(canvas: Image.Image) -> None:
    overlay = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    # Center 256-unit viewBox inside 1024px canvas at scale 3.45 (883px wide)
    scale = 3.45
    off = (canvas.width - 256 * scale) / 2.0

    def p(coords: list[tuple[float, float]]) -> list[tuple[float, float]]:
        return [(off + x * scale, off + y * scale) for x, y in coords]

    # Subtle checkerboard accents (matching SVG rects)
    r_rad = int(20 * scale)
    d.rounded_rectangle(
        [off + 128 * scale, off + 32 * scale, off + 224 * scale, off + 128 * scale],
        radius=r_rad,
        fill=SUBTLE,
    )
    d.rounded_rectangle(
        [off + 32 * scale, off + 128 * scale, off + 128 * scale, off + 224 * scale],
        radius=r_rad,
        fill=SUBTLE,
    )

    # White geometric knight/crown polygons (exact SVG coordinates)
    d.polygon(p([(113, 34), (99.5, 52), (103, 71), (113, 62.5)]), fill=WHITE)
    d.polygon(p([(143, 34), (156.5, 52), (153, 71), (143, 62.5)]), fill=WHITE)
    d.polygon(p([(98, 84), (116, 102), (121.5, 148), (115, 148), (115, 141), (98, 110)]), fill=WHITE)
    d.polygon(p([(158, 84), (140, 102), (134.5, 148), (141, 148), (141, 141), (158, 110)]), fill=WHITE)
    d.polygon(p([(115, 155), (141, 155), (136, 166.5), (120, 166.5)]), fill=WHITE)
    d.polygon(
        p([
            (103.5, 129), (85, 179), (100, 194), (84, 206.5), (84, 211),
            (172, 211), (172, 206.5), (156, 194), (171, 179), (152.5, 129),
            (146.5, 141), (146.5, 159), (133.5, 172), (131.5, 198),
            (124.5, 198), (122.5, 172), (109.5, 159), (109.5, 141),
        ]),
        fill=WHITE,
    )

    # Gold 4-point star + plinth
    star_pts = (
        quad_bezier((128, 29), (129.5, 74.5), (146.5, 78))
        + quad_bezier((146.5, 78), (129.5, 81.5), (128, 127))
        + quad_bezier((128, 127), (126.5, 81.5), (109.5, 78))
        + quad_bezier((109.5, 78), (126.5, 74.5), (128, 29))
    )
    d.polygon(p(star_pts), fill=GOLD)
    d.polygon(p([(82, 217.5), (174, 217.5), (178, 226.5), (78, 226.5)]), fill=GOLD)
    canvas.alpha_composite(overlay)


def main() -> None:
    root = Path(__file__).resolve().parents[2]
    xcassets = root / "chessmind" / "ios" / "Runner" / "Assets.xcassets"
    for name, c1, c2 in ALT_ICONS:
        out_dir = xcassets / f"{name}.appiconset"
        out_dir.mkdir(parents=True, exist_ok=True)
        canvas = make_gradient(1024, c1, c2)
        draw_mark_foreground(canvas)
        opaque_1024 = canvas.convert("RGB")

        images_meta = []
        for filename, size_str, idiom, scale_str, px_size in SIZES:
            img = opaque_1024 if px_size == 1024 else opaque_1024.resize((px_size, px_size), Image.Resampling.LANCZOS)
            img.save(out_dir / filename, format="PNG", optimize=True)
            images_meta.append({
                "size": size_str,
                "idiom": idiom,
                "filename": filename,
                "scale": scale_str,
            })

        (out_dir / "Contents.json").write_text(
            json.dumps({"images": images_meta, "info": {"version": 1, "author": "xcode"}}, indent=2),
            encoding="utf-8",
        )
        print(f"Generated iOS alternate icon set: {name}")


if __name__ == "__main__":
    main()
