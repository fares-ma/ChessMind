# Imported visual assets — provenance

**Source: `lotus_chess_4.0.6`** (Android APK, `assets/flutter_assets/assets/**`).
Imported for the owner's personal, non-published build of ChessMind (owner
decision, 2026-12-11). Do not ship these files in a public store build without
re-checking the licences below.

| ChessMind path | Lotus source | Processing | Licence notes |
|---|---|---|---|
| `assets/pieces/wood3d/{w,b}{K,Q,R,B,N,P}.webp` (+ `2.0x/`) | `pieces/wood3d/*_*.png` (272×272) | cropped to the union piece box (21,22)-(251,252), resized to 128/256 px, WebP q88 | Lotus artwork |
| `assets/pieces/bubblegum/…webp` (+ `2.0x/`) | `pieces/bubblegum/*.svg` | rasterized with resvg at 128/256 px, lossless WebP | recoloured Chessnut → Apache-2.0 (`licenses/chessnut_apache_2.0.txt`) |
| RhosGFX set | `pieces/rhosgfx/*.svg` | **not copied**: pixel-identical to chessground's bundled `PieceSet.rhosgfx`, which is used instead | — |
| Lotus default set | `pieces/*.svg` | **not copied**: identical to CBurnett (already `PieceSetOption.cburnett`) | — |
| Chessnut set | `pieces/chessnut/*.svg` | **not copied**: identical to chessground's `PieceSet.chessnut` | Apache-2.0 |
| `assets/icons/achievements/{rank}_{active,inactive}.webp` | `icons/achievements/*.svg` (`starter.svg` has no inactive variant; ours is a desaturated copy) | resvg ×4 zoom, lossless WebP (keeps the SVG drop shadows that flutter_svg would drop) | Lotus artwork |
| `assets/icons/badges/*.webp` | `icons/medal_*`, `trophy_*`, `flame_new`, `star_*`, `rating_wreath`, `post_*`, `lesson_finish` (.svg) | resvg ×2–3, lossless WebP | Lotus artwork; glyph icons derive from Tabler Icons → MIT (`licenses/tabler_icons_mit.txt`) |
| `assets/icons/tab_bar/{learn,play,games}_solid.svg` | `icons/tab_bar/*_solid.svg` | copied as-is (single-path glyphs, tinted at runtime by the nav bar theme) | Lotus artwork |
| `assets/branding/player_card/*.webp` | `player_card/bands_{gold,silver,rainbow}`, `petals`, `clouds` (.webp) | copied as-is (`clouds` re-encoded q70) | Lotus artwork |

Also bundled with Lotus and relevant to the board renderer: Staunton vectors
(MIT, `licenses/staunton_mit.txt`).

Board palettes: Lotus names its palettes `lotus`, `brown`, `green`, `coral`,
`olive`, `purple` (from `libapp.so` strings). Their hex values are compiled
into AOT code and were not recoverable, so `CmBoardSchemes.lotus` / `.coral`
in `lib/core/theme/app_theme.dart` are calibrated look-alikes; `purple`,
`brown`, `green` and `olive` use chessground's schemes.

Celebrations: Lotus plays `icons/animations/star_burst.json` and `light.json`
with `package:lottie`. ChessMind does **not** bundle those files; the effect is
re-implemented natively in `lib/core/widgets/lotus_celebration.dart`.

Regenerate with `scripts/gen_pieces.py <repo>/assets/pieces` and
`scripts/gen_icons.py <repo>` (Python + Pillow + resvg-py; paths inside point
at the extracted APK).
