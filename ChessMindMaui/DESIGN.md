# Fares Chess — Design System (`Sovereign Grandmaster Atelier` V10)

## Brand Identity
- **Mark:** Architectural `F` + Chess Knight negative-space monogram (`appiconfg.svg` / `ic_brand_mark.svg`) rendered in Champagne Gold `#E5C07B` over Sovereign Obsidian `#08090C`.

## Surface & Color Tokens
- **Dark Mode (Sovereign Obsidian):** Canvas `#08090C`, Elevated Card `#111319`, Nested Surface `#181C24`, Hairline `#252B37`, Primary Ink `#F5F7FA`, Muted Steel `#929AA8`, Champagne Gold Tint `#E5C07B` (`OnPrimary #08090C`), Imperial Crimson `#C94A5A`, iOS Green `#30D158`, Sky `#38BDF8`.
- **Light Mode (Museum Parchment):** Canvas `#F7F4EC`, Inset Card `#FFFDF8`, Elevated `#EDE7D9`, Hairline `#DCD3C1`, Primary Ink `#1C1C1E`, Muted Ink `#635D53`, Deep Champagne Tint `#9B7228`, Imperial Crimson `#C94A5A`.
- **Signature Board:** `WalnutIvory` (`#F3ECE0` / `#6F4E37`) alongside 7 classic board themes.

## Typography & Layout
- **Font:** `Cairo` (`Regular`, `SemiBold`, `Bold`) with user-configurable sizing (`Normal`, `Large` default, `ExtraLarge`) and `>= 13.5pt` caption floor.
- **Scaffolds:** iOS-style focused home hierarchy (one Hero Today card + inset grouped utility rows), hairline dividers instead of nested cards, and `ResponsiveLayoutCalculator` switching between Phone/Portrait-Tablet stacks and Landscape Tablet split-screen (`width >= 720 && width >= height * 1.05`).

## Motion
- `MotionKit` tactile spring press (`0.965 -> 1.0` with `Easing.SpringOut`), smooth `ChessEvalBarView` easing (`240ms`), piece slide-and-settle (`175ms`), and full support for the `ReduceMotion` preference.
