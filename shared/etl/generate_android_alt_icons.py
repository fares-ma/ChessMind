#!/usr/bin/env python3
"""Generate crisp Android raster PNG launcher icons for all 6 alternate themes across mdpi..xxxhdpi."""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

from generate_ios_alt_icons import ALT_ICONS, draw_mark_foreground, make_gradient

# (option_suffix, primary, secondary)
ANDROID_ICONS: list[tuple[str, tuple[int, int, int], tuple[int, int, int]]] = [
    ("lotus", (0xFF, 0x85, 0x00), (0xFF, 0x4E, 0x00)),
    ("blue", (0x0A, 0x84, 0xFF), (0x1D, 0x4E, 0xD8)),
    ("emerald", (0x10, 0xB9, 0x81), (0x04, 0x78, 0x57)),
    ("violet", (0x8B, 0x5C, 0xF6), (0x6D, 0x28, 0xD9)),
    ("gold", (0xF5, 0x9E, 0x0B), (0xB4, 0x53, 0x09)),
    ("crimson", (0xE1, 0x1D, 0x48), (0x9F, 0x12, 0x39)),
]

DENSITIES: list[tuple[str, int]] = [
    ("mipmap-mdpi", 48),
    ("mipmap-hdpi", 72),
    ("mipmap-xhdpi", 96),
    ("mipmap-xxhdpi", 144),
    ("mipmap-xxxhdpi", 192),
]


def make_rounded_mask(size: int, radius: int) -> Image.Image:
    # Supersample 4x for silky-smooth anti-aliased squircle/rounded corners.
    hi = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(hi)
    d.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=radius * 4, fill=255)
    return hi.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    root = Path(__file__).resolve().parents[2]
    res_dir = root / "chessmind" / "android" / "app" / "src" / "main" / "res"
    _ = ALT_ICONS  # imported for shared color definitions consistency
    base_size = 1024
    mask_1024 = make_rounded_mask(base_size, int(base_size * 0.22))

    for suffix, c1, c2 in ANDROID_ICONS:
        canvas = make_gradient(base_size, c1, c2)
        draw_mark_foreground(canvas)
        # Apply crisp rounded-square silhouette matching ic_launcher.png
        r, g, b, _ = canvas.split()
        master = Image.merge("RGBA", (r, g, b, mask_1024))

        for folder, px_size in DENSITIES:
            out_dir = res_dir / folder
            out_dir.mkdir(parents=True, exist_ok=True)
            resized = master.resize((px_size, px_size), Image.Resampling.LANCZOS)
            resized.save(out_dir / f"ic_launcher_{suffix}.png", format="PNG", optimize=True)
        print(f"Generated Android mipmap PNGs: ic_launcher_{suffix}.png (mdpi..xxxhdpi)")


if __name__ == "__main__":
    main()
