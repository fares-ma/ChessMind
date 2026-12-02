"""Generate bespoke brand crests, Android adaptive launcher icons, Lotus move-quality SVG badges, and shared fonts."""

from __future__ import annotations

from pathlib import Path
import shutil
import urllib.request

from PIL import Image, ImageDraw

ROOT = Path(r"c:\Users\Fares\Desktop\Chess")
SHARED = ROOT / "shared"
BRANDING = SHARED / "branding"
BADGES = BRANDING / "badges"
FONTS = SHARED / "fonts"


FLUTTER_EMBLEM_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="none">
  <defs>
    <linearGradient id="bg" x1="16" y1="16" x2="240" y2="240" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#0D1620"/>
      <stop offset="100%" stop-color="#070B10"/>
    </linearGradient>
    <linearGradient id="emerald" x1="56" y1="40" x2="204" y2="216" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#00F5A8"/>
      <stop offset="55%" stop-color="#10B981"/>
      <stop offset="100%" stop-color="#38BDF8"/>
    </linearGradient>
    <linearGradient id="ring" x1="32" y1="24" x2="224" y2="232" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#10B981" stop-opacity="0.7"/>
      <stop offset="100%" stop-color="#38BDF8" stop-opacity="0.25"/>
    </linearGradient>
  </defs>
  <rect x="12" y="12" width="232" height="232" rx="56" fill="url(#bg)" stroke="url(#ring)" stroke-width="5"/>
  <!-- Telemetry radar arc -->
  <path d="M52 128 A76 76 0 0 1 196 92" stroke="#38BDF8" stroke-width="3.5" stroke-linecap="round" stroke-dasharray="6 8" opacity="0.45"/>
  <!-- Sculpted Geometric Grandmaster Knight -->
  <path d="M84 198 H176 C179 198 182 195 182 191 V181 C182 177 179 174 175 174 H85 C81 174 78 177 78 181 V191 C78 195 81 198 84 198 Z" fill="url(#emerald)"/>
  <path d="M90 166 H168 L161 134 C158 119 165 103 177 92 L184 85 C187 82 186 77 182 75 L164 67 L169 49 C170 45 166 42 162 44 L141 56 C122 53 102 62 91 79 L74 105 C71 110 73 116 79 118 L101 123 C106 124 108 130 105 134 L90 166 Z" fill="url(#emerald)"/>
  <!-- Facet cut & glowing eye -->
  <path d="M123 76 L148 68 L138 98 Z" fill="#071318" opacity="0.42"/>
  <circle cx="136" cy="80" r="5.5" fill="#071318"/>
  <circle cx="137.5" cy="79" r="2.2" fill="#E0F2FE"/>
</svg>
"""

MAUI_CREST_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="none">
  <defs>
    <linearGradient id="bg" x1="20" y1="16" x2="236" y2="240" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#141720"/>
      <stop offset="100%" stop-color="#08090C"/>
    </linearGradient>
    <linearGradient id="gold" x1="60" y1="36" x2="196" y2="216" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#F6DFA4"/>
      <stop offset="50%" stop-color="#E5C07B"/>
      <stop offset="100%" stop-color="#B68B40"/>
    </linearGradient>
  </defs>
  <rect x="12" y="12" width="232" height="232" rx="54" fill="url(#bg)" stroke="url(#gold)" stroke-width="5"/>
  <path d="M128 34 L140 50 L158 42 L152 62 H104 L98 42 L116 50 Z" fill="url(#gold)"/>
  <path d="M84 202 H174 C178 202 180 199 180 195 V185 C180 181 177 178 173 178 H85 C81 178 78 181 78 185 V195 C78 199 80 202 84 202 Z" fill="url(#gold)"/>
  <path d="M92 170 H166 L159 138 C156 123 163 107 175 96 L181 90 C184 87 183 82 179 80 L161 72 L145 66 C125 63 105 71 93 87 L77 111 C74 116 76 122 82 124 L103 128 C108 129 110 135 107 139 L92 170 Z" fill="url(#gold)"/>
  <circle cx="136" cy="88" r="5" fill="#08090C"/>
</svg>
"""

MAUI_FG_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="none">
  <defs>
    <linearGradient id="gold" x1="68" y1="48" x2="190" y2="208" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#F6DFA4"/>
      <stop offset="55%" stop-color="#E5C07B"/>
      <stop offset="100%" stop-color="#B68B40"/>
    </linearGradient>
  </defs>
  <path d="M128 48 L138 62 L154 55 L149 72 H107 L102 55 L118 62 Z" fill="url(#gold)"/>
  <rect x="82" y="178" width="92" height="18" rx="6" fill="url(#gold)"/>
  <path d="M94 170 H164 L157 140 C154 126 161 111 172 100 L177 95 C180 92 179 87 175 85 L158 78 C138 72 112 78 98 95 L83 116 C80 121 82 126 88 128 L106 132 C110 133 112 138 109 142 L94 170 Z" fill="url(#gold)"/>
  <circle cx="136" cy="94" r="4.8" fill="#08090C"/>
</svg>
"""

IC_BOLT_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">
  <path d="M13 2L4 14H11L10 22L20 10H13L13 2Z" fill="#E5C07B"/>
</svg>
"""

BADGE_SPECS = {
    "brilliant": ("#06B6D4", "#083344", "!!"),
    "great": ("#38BDF8", "#082F49", "!"),
    "best": ("#10B981", "#052E16", "★"),
    "good": ("#22C55E", "#052E16", "✓"),
    "book": ("#D97706", "#451A03", "B"),
    "inaccuracy": ("#FACC15", "#422006", "?!"),
    "mistake": ("#FB923C", "#431407", "?"),
    "blunder": ("#EF4444", "#450A0A", "??"),
}


def draw_flutter_launcher_png(size: int) -> Image.Image:
    scale = size / 256.0
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pad = int(10 * scale)
    rad = int(56 * scale)
    d.rounded_rectangle(
        [pad, pad, size - pad, size - pad],
        radius=rad,
        fill=(11, 17, 23, 255),
        outline=(16, 185, 129, 220),
        width=max(2, int(6 * scale)),
    )

    def pt(x: float, y: float) -> tuple[float, float]:
        return (x * scale, y * scale)

    knight_poly = [
        pt(90, 168),
        pt(168, 168),
        pt(160, 134),
        pt(178, 92),
        pt(184, 84),
        pt(164, 68),
        pt(168, 48),
        pt(142, 57),
        pt(112, 62),
        pt(91, 80),
        pt(75, 108),
        pt(103, 124),
        pt(105, 135),
    ]
    d.polygon(knight_poly, fill=(16, 215, 152, 255))
    d.rounded_rectangle(
        [int(80 * scale), int(175 * scale), int(178 * scale), int(196 * scale)],
        radius=max(2, int(6 * scale)),
        fill=(56, 189, 248, 255),
    )
    eye_r = max(1, int(5 * scale))
    cx, cy = int(136 * scale), int(81 * scale)
    d.ellipse([cx - eye_r, cy - eye_r, cx + eye_r, cy + eye_r], fill=(11, 17, 23, 255))
    return img


def main() -> None:
    BRANDING.mkdir(parents=True, exist_ok=True)
    BADGES.mkdir(parents=True, exist_ok=True)
    FONTS.mkdir(parents=True, exist_ok=True)

    (BRANDING / "flutter_telemetry_emblem.svg").write_text(FLUTTER_EMBLEM_SVG, encoding="utf-8")
    (BRANDING / "maui_atelier_crest.svg").write_text(MAUI_CREST_SVG, encoding="utf-8")
    (BRANDING / "maui_appiconfg.svg").write_text(MAUI_FG_SVG, encoding="utf-8")

    # Update MAUI brand icons + missing ic_bolt.svg + remove unused dotnet_bot.png
    maui_img_dir = ROOT / "ChessMindMaui" / "src" / "ChessMind.Maui" / "Resources" / "Images"
    maui_icon_dir = ROOT / "ChessMindMaui" / "src" / "ChessMind.Maui" / "Resources" / "AppIcon"
    (maui_img_dir / "ic_brand_mark.svg").write_text(MAUI_CREST_SVG, encoding="utf-8")
    (maui_img_dir / "ic_bolt.svg").write_text(IC_BOLT_SVG, encoding="utf-8")
    (maui_icon_dir / "appiconfg.svg").write_text(MAUI_FG_SVG, encoding="utf-8")
    dotnet_bot = maui_img_dir / "dotnet_bot.png"
    if dotnet_bot.exists():
        dotnet_bot.unlink()

    # Update Flutter Android mipmap launcher icons so tablet home screen shows crisp Telemetry Knight emblem!
    res_dir = ROOT / "chessmind" / "android" / "app" / "src" / "main" / "res"
    mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, px in mipmaps.items():
        target = res_dir / folder / "ic_launcher.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        draw_flutter_launcher_png(px).save(target, format="PNG")

    # Generate 8 crisp Lotus-style Move Classification SVG Badges
    for name, (bg, fg, sym) in BADGE_SPECS.items():
        fsize = "17" if len(sym) == 1 else "14"
        svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 36 36">
  <circle cx="18" cy="18" r="16.5" fill="{bg}" stroke="#FFFFFF" stroke-width="2.2"/>
  <text x="18" y="23.5" text-anchor="middle" font-family="Arial, sans-serif" font-weight="900" font-size="{fsize}" fill="{fg}">{sym}</text>
</svg>
"""
        (BADGES / f"badge_{name}.svg").write_text(svg, encoding="utf-8")

    # Copy Cairo multi-weight fonts from MAUI into shared/fonts so Flutter gets genuine Arabic + Latin weights!
    maui_fonts = ROOT / "ChessMindMaui" / "src" / "ChessMind.Maui" / "Resources" / "Fonts"
    for fname in ("Cairo-Regular.ttf", "Cairo-SemiBold.ttf", "Cairo-Bold.ttf", "OpenSans-Regular.ttf", "OpenSans-Semibold.ttf"):
        src = maui_fonts / fname
        if src.exists():
            shutil.copy2(src, FONTS / fname)

    # Also fetch Inter-Regular / Medium / Bold TTF (OFL) if reachable for crisp tabular numerals
    inter_urls = {
        "Inter-Regular.ttf": "https://raw.githubusercontent.com/google/fonts/main/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf",
    }
    for fname, url in inter_urls.items():
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "ChessMindBuilder/2.0"})
            with urllib.request.urlopen(req, timeout=15) as r:
                (FONTS / fname).write_bytes(r.read())
        except Exception as e:
            print(f"Optional Inter font download skipped: {e}")

    print("Branding, launcher icons, SVG badges, and fonts ready!")


if __name__ == "__main__":
    main()
