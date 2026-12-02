"""Minimalistic, Apple-inspired bilingual (AR/EN) product landing page for ChessMind."""

from __future__ import annotations

import html
import json
import os
from typing import Any


def load_release_metadata(apk_path: str, meta_path: str) -> dict[str, Any]:
    """Reads live APK metadata dynamically so every new APK upload auto-updates the site."""
    meta: dict[str, Any] = {
        "version": "7.1.0",
        "updated_at": "",
        "filename": "ChessMind-v7.1-Release.apk",
        "notes_ar": "تصميم Apple Obsidian الجديد، نواة Rust الأصلية، مدرب ذكاء اصطناعي مدمج، وأداء فائق أوفلاين.",
        "notes_en": "Apple Obsidian iOS-inspired design, native Rust FFI core, built-in AI Coach, and instant offline play.",
    }
    if os.path.isfile(meta_path):
        try:
            with open(meta_path, "r", encoding="utf-8") as fh:
                raw = json.load(fh)
            if isinstance(raw, dict):
                for key in ("version", "updated_at", "filename", "notes_ar", "notes_en"):
                    val = raw.get(key)
                    if isinstance(val, str) and val.strip():
                        meta[key] = val.strip()
        except Exception:
            pass

    has_apk = os.path.isfile(apk_path)
    size_bytes = os.path.getsize(apk_path) if has_apk else 0
    meta["has_apk"] = has_apk
    meta["size_mb"] = f"{size_bytes / (1024 * 1024):.1f}" if has_apk and size_bytes > 0 else ""
    return meta


def render_landing_html(
    *,
    puzzles_count: int,
    openings_count: int,
    release: dict[str, Any],
) -> str:
    version = html.escape(str(release.get("version", "7.1.0")))
    size_mb = html.escape(str(release.get("size_mb", "")))
    updated_at = html.escape(str(release.get("updated_at", "")))
    notes_ar = html.escape(str(release.get("notes_ar", "")))
    notes_en = html.escape(str(release.get("notes_en", "")))
    has_apk = bool(release.get("has_apk", False))

    puzzles_fmt = f"{puzzles_count:,}"
    openings_fmt = f"{openings_count:,}"

    dl_label_ar = (
        f"تحميل للأندرويد · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"تحميل للأندرويد · v{version}"
    )
    dl_label_en = (
        f"Download for Android · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"Download for Android · v{version}"
    )
    dl_href = "/download/chessmind-latest.apk" if has_apk else "#download"

    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="theme-color" content="#050609" />
<meta name="author" content="Fares Mohamed — فارس محمد" />
<meta name="description" content="ChessMind — تطبيق تدريب الشطرنج الاحترافي للهاتف والتابلت من تصميم وتطوير م. فارس محمد (Fares Mohamed)." />
<meta property="og:title" content="ChessMind — عقل الشطرنج | تصميم وتطوير م. فارس محمد" />
<meta property="og:description" content="تطبيق شطرنج احترافي للهاتف والتابلت بنواة Rust، محرك Stockfish 17، ومدرب ذكاء اصطناعي مدمج. من تصميم وتطوير م. فارس محمد (Fares Mohamed)." />
<meta property="og:image" content="https://chess.digitbox.tech/static/hero_chess.jpg" />
<meta property="og:type" content="website" />
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Cdefs%3E%3ClinearGradient id='g' x1='0' y1='0' x2='1' y2='1'%3E%3Cstop offset='0' stop-color='%23EED091'/%3E%3Cstop offset='1' stop-color='%23C6984E'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect width='32' height='32' rx='9' fill='url(%23g)'/%3E%3Cpath d='M22 25H10v-2.2c0-1.6 1.2-2.9 2.8-2.9h.6c.4-1.6.1-3.5-.9-4.9l-2.2.9-1.1-2 2.7-3.2c.5-.6 1.1-1 1.8-1.2L15 8l1.5 1.6c3.2.5 5.6 3.2 5.7 6.5 0 1.6-.6 3.2-1.5 4.4h.5c.7 0 1.2.5 1.2 1.2V25z' fill='%23090A0D'/%3E%3C/svg%3E" />
<title>ChessMind — عقل الشطرنج | م. فارس محمد · Fares Mohamed</title>
<link rel="preconnect" href="https://fonts.googleapis.com" />
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
<link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;500;600;700;800&family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet" />
<style>
  :root {{
    color-scheme: dark;
    --bg: #050609;
    --surface: #0D0F14;
    --surface-2: #151821;
    --border: rgba(232, 198, 134, 0.14);
    --border-soft: rgba(255, 245, 225, 0.07);
    --text: #F7F3EA;
    --muted: #9A958C;
    --blue: #58A6FF;
    --blue-hover: #79B8FF;
    --green: #34D399;
    --amber: #E5B96A;
    --gold: #E5C17B;
    --gold-bright: #F3D79B;
    --gold-deep: #C4964B;
    --gold-border: rgba(229, 193, 123, 0.30);
    --radius: 22px;
  }}

  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html {{ scroll-behavior: smooth; background: var(--bg); }}
  ::selection {{ background: rgba(229, 193, 123, 0.32); color: #fff; }}
  ::-webkit-scrollbar {{ width: 8px; }}
  ::-webkit-scrollbar-track {{ background: #050609; }}
  ::-webkit-scrollbar-thumb {{ background: #262421; border-radius: 99px; }}

  body {{
    font-family: "Cairo", "Inter", -apple-system, BlinkMacSystemFont, sans-serif;
    background:
      radial-gradient(ellipse 75% 38% at 50% -6%, rgba(229, 178, 92, 0.14), transparent 72%),
      radial-gradient(ellipse 46% 30% at 86% 18%, rgba(44, 72, 128, 0.10), transparent 70%),
      radial-gradient(ellipse 44% 28% at 14% 78%, rgba(212, 158, 76, 0.08), transparent 70%),
      var(--bg);
    color: var(--text);
    line-height: 1.65;
    -webkit-font-smoothing: antialiased;
    overflow-x: hidden;
  }}
  html[lang="en"] body {{
    font-family: "Inter", "Cairo", -apple-system, BlinkMacSystemFont, sans-serif;
  }}

  a {{ color: inherit; text-decoration: none; }}
  button {{ font: inherit; color: inherit; background: none; border: 0; cursor: pointer; }}
  :focus-visible {{ outline: 2px solid var(--gold); outline-offset: 3px; border-radius: 10px; }}

  .container {{
    width: 100%;
    max-width: 1080px;
    margin: 0 auto;
    padding: 0 24px;
  }}

  /* Sticky Frosted Obsidian Navbar */
  .nav {{
    position: sticky;
    top: 0;
    z-index: 40;
    backdrop-filter: saturate(160%) blur(22px);
    -webkit-backdrop-filter: saturate(160%) blur(22px);
    background: rgba(5, 6, 9, 0.78);
    border-bottom: 0.5px solid var(--border-soft);
  }}
  .nav-inner {{
    height: 66px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
  }}
  .brand {{
    display: inline-flex;
    align-items: center;
    gap: 10px;
    font-weight: 800;
    font-size: 17px;
    letter-spacing: -0.02em;
  }}
  .brand-mark {{
    width: 34px;
    height: 34px;
    border-radius: 10px;
    background: linear-gradient(135deg, var(--gold-bright) 0%, var(--gold-deep) 100%);
    box-shadow: 0 6px 18px rgba(229, 193, 123, 0.24);
    display: grid;
    place-items: center;
    flex-shrink: 0;
  }}
  .nav-links {{
    display: flex;
    align-items: center;
    gap: 26px;
    font-size: 14px;
    color: var(--muted);
  }}
  .nav-links a {{ transition: color 0.18s ease; }}
  .nav-links a:hover {{ color: var(--gold-bright); }}
  .nav-actions {{
    display: flex;
    align-items: center;
    gap: 10px;
  }}
  .lang-btn {{
    padding: 7px 13px;
    border-radius: 999px;
    border: 0.5px solid var(--border);
    background: rgba(255, 245, 225, 0.04);
    font-size: 12.5px;
    font-weight: 700;
    color: var(--text);
    transition: background 0.18s ease, border-color 0.18s ease;
  }}
  .lang-btn:hover {{ background: rgba(229, 193, 123, 0.12); border-color: var(--gold-border); }}
  .nav-cta {{
    padding: 8px 17px;
    border-radius: 999px;
    background: linear-gradient(135deg, var(--gold-bright) 0%, var(--gold-deep) 100%);
    color: #090A0D;
    font-size: 13px;
    font-weight: 800;
    box-shadow: 0 6px 18px rgba(229, 193, 123, 0.22);
    transition: filter 0.18s ease, transform 0.18s ease;
  }}
  .nav-cta:hover {{ filter: brightness(1.07); transform: translateY(-1px); }}

  /* Hero */
  .hero {{
    padding: 74px 0 42px;
    text-align: center;
  }}
  .hero h1 {{
    font-size: clamp(2.15rem, 5.2vw, 3.85rem);
    font-weight: 800;
    line-height: 1.15;
    letter-spacing: -0.03em;
    max-width: 18ch;
    margin: 0 auto 18px;
    text-wrap: balance;
    color: #FDFBF7;
  }}
  .hero-lead {{
    font-size: clamp(1rem, 1.8vw, 1.18rem);
    color: var(--muted);
    max-width: 58ch;
    margin: 0 auto 30px;
  }}
  .hero-cta-row {{
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    align-items: center;
    gap: 12px;
    margin-bottom: 16px;
  }}
  .btn-primary {{
    display: inline-flex;
    align-items: center;
    gap: 10px;
    padding: 15px 30px;
    border-radius: 999px;
    background: linear-gradient(135deg, var(--gold-bright) 0%, var(--gold-deep) 100%);
    color: #090A0D;
    font-weight: 800;
    font-size: 15.5px;
    box-shadow: 0 14px 36px rgba(229, 185, 106, 0.26);
    transition: transform 0.22s cubic-bezier(.16,1,.3,1), filter 0.2s ease, box-shadow 0.22s ease;
  }}
  .btn-primary:hover {{ filter: brightness(1.07); transform: translateY(-2px); box-shadow: 0 18px 42px rgba(229, 185, 106, 0.34); }}
  .btn-ghost {{
    display: inline-flex;
    align-items: center;
    gap: 8px;
    padding: 14px 23px;
    border-radius: 999px;
    border: 0.5px solid var(--border);
    background: rgba(255, 248, 232, 0.04);
    color: var(--text);
    font-weight: 600;
    font-size: 14.5px;
    transition: background 0.18s ease, border-color 0.18s ease;
  }}
  .btn-ghost:hover {{ background: rgba(229, 193, 123, 0.10); border-color: var(--gold-border); }}
  .hero-creator-pill {{
    display: inline-flex;
    align-items: center;
    gap: 12px;
    padding: 7px 18px 7px 9px;
    margin-top: 8px;
    border-radius: 999px;
    background: rgba(15, 17, 22, 0.85);
    border: 0.5px solid var(--gold-border);
    box-shadow: 0 10px 28px rgba(0, 0, 0, 0.45);
    transition: background 0.2s ease, transform 0.2s ease, border-color 0.2s ease;
  }}
  html[dir="rtl"] .hero-creator-pill {{
    padding: 7px 9px 7px 18px;
  }}
  .hero-creator-pill:hover {{
    background: rgba(229, 193, 123, 0.11);
    border-color: rgba(229, 193, 123, 0.56);
    transform: translateY(-1px);
  }}
  .hero-creator-thumb {{
    width: 38px;
    height: 38px;
    border-radius: 999px;
    object-fit: cover;
    object-position: 64% 22%;
    border: 1.5px solid var(--gold);
    flex-shrink: 0;
  }}
  .hero-creator-text {{
    display: flex;
    flex-direction: column;
    text-align: start;
    line-height: 1.25;
  }}
  .hero-creator-role {{
    font-size: 11px;
    font-weight: 700;
    color: var(--gold);
    letter-spacing: 0.02em;
  }}
  .hero-creator-name {{
    font-size: 15.5px;
    font-weight: 800;
    color: #FFFFFF;
    letter-spacing: -0.01em;
  }}

  /* Hero Artwork Stage */
  .hero-stage {{
    position: relative;
    margin: 40px auto 0;
    max-width: 960px;
    border-radius: 28px;
    overflow: hidden;
    background: #000;
    border: 0.5px solid var(--border-soft);
    box-shadow: 0 36px 90px rgba(0, 0, 0, 0.85);
  }}
  .hero-stage img {{
    width: 100%;
    height: auto;
    display: block;
    transform: scale(1.01);
    animation: floatSlow 9s ease-in-out infinite alternate;
  }}
  @keyframes floatSlow {{
    from {{ transform: scale(1.01) translateY(0px); }}
    to {{ transform: scale(1.035) translateY(-6px); }}
  }}
  .hero-stage::after {{
    content: "";
    position: absolute;
    inset: 0;
    background: linear-gradient(180deg, rgba(0,0,0,0) 62%, rgba(0,0,0,0.88) 100%);
    pointer-events: none;
  }}
  .stage-caption {{
    position: absolute;
    left: 24px;
    right: 24px;
    bottom: 20px;
    z-index: 2;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
    flex-wrap: wrap;
    font-size: 13px;
    color: rgba(245, 245, 247, 0.88);
  }}
  .live-dot {{
    display: inline-flex;
    align-items: center;
    gap: 8px;
    font-weight: 600;
  }}
  .live-dot i {{
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--green);
    box-shadow: 0 0 12px var(--green);
    display: inline-block;
    animation: pulseDot 2.4s ease-in-out infinite;
  }}
  @keyframes pulseDot {{
    0%, 100% {{ opacity: 1; transform: scale(1); }}
    50% {{ opacity: 0.5; transform: scale(0.82); }}
  }}

  /* Quiet Numbers Strip */
  .numbers {{
    padding: 56px 0;
    border-top: 0.5px solid var(--border-soft);
    border-bottom: 0.5px solid var(--border-soft);
    margin-top: 64px;
  }}
  .numbers-grid {{
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 24px;
    text-align: center;
  }}
  .num-val {{
    font-size: clamp(1.55rem, 2.8vw, 2.2rem);
    font-weight: 800;
    letter-spacing: -0.02em;
    font-variant-numeric: tabular-nums;
    color: var(--text);
  }}
  .num-lbl {{
    font-size: 13px;
    color: var(--muted);
    margin-top: 4px;
  }}

  /* Editorial Sections */
  section.chapter {{
    padding: 88px 0;
    border-bottom: 0.5px solid var(--border-soft);
  }}
  .split {{
    display: grid;
    grid-template-columns: 1.05fr 0.95fr;
    gap: 52px;
    align-items: center;
  }}
  .split.reverse .split-visual {{ order: -1; }}
  .chapter h2 {{
    font-size: clamp(1.65rem, 3.2vw, 2.45rem);
    font-weight: 800;
    line-height: 1.22;
    letter-spacing: -0.025em;
    margin-bottom: 14px;
    text-wrap: balance;
  }}
  .chapter p {{
    color: var(--muted);
    font-size: 15.5px;
    max-width: 54ch;
    margin-bottom: 20px;
  }}
  .points {{
    list-style: none;
    display: grid;
    gap: 12px;
  }}
  .points li {{
    display: flex;
    align-items: flex-start;
    gap: 10px;
    font-size: 14.5px;
    color: rgba(245, 245, 247, 0.92);
  }}
  .points svg {{ flex-shrink: 0; margin-top: 4px; color: var(--green); }}

  /* Interactive Coach Demo Surface */
  .demo-panel {{
    background: var(--surface);
    border: 0.5px solid var(--border);
    border-radius: var(--radius);
    padding: 22px;
    box-shadow: 0 22px 60px rgba(0, 0, 0, 0.55);
  }}
  .demo-header {{
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding-bottom: 14px;
    border-bottom: 0.5px solid var(--border-soft);
    margin-bottom: 16px;
  }}
  .demo-title {{
    display: flex;
    align-items: center;
    gap: 9px;
    font-weight: 700;
    font-size: 14.5px;
  }}
  .demo-badge {{
    padding: 4px 11px;
    border-radius: 999px;
    font-size: 11.5px;
    font-weight: 700;
    background: rgba(229, 193, 123, 0.14);
    color: var(--gold-bright);
    border: 0.5px solid rgba(229, 193, 123, 0.26);
  }}
  .demo-pills {{
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    margin-bottom: 16px;
  }}
  .demo-pill {{
    padding: 8px 13px;
    border-radius: 999px;
    border: 0.5px solid var(--border-soft);
    background: var(--surface-2);
    font-size: 12.5px;
    font-weight: 600;
    color: var(--muted);
    transition: all 0.18s ease;
  }}
  .demo-pill.active, .demo-pill:hover {{
    color: var(--gold-bright);
    border-color: var(--gold-border);
    background: rgba(229, 193, 123, 0.13);
  }}
  .demo-reply {{
    background: #101218;
    border: 0.5px solid var(--border-soft);
    border-radius: 16px;
    padding: 16px;
    font-size: 14px;
    line-height: 1.7;
    color: var(--text);
    min-height: 108px;
    transition: opacity 0.2s ease;
  }}
  .demo-move-row {{
    display: flex;
    align-items: center;
    gap: 10px;
    margin-bottom: 10px;
  }}
  .move-tag {{
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-width: 30px;
    height: 24px;
    padding: 0 8px;
    border-radius: 8px;
    font-size: 12px;
    font-weight: 800;
    font-variant-numeric: tabular-nums;
  }}
  .move-tag.brilliant {{ background: rgba(48, 209, 88, 0.18); color: var(--green); }}
  .move-tag.blunder {{ background: rgba(255, 69, 58, 0.18); color: #FF453A; }}
  .move-tag.best {{ background: rgba(10, 132, 255, 0.18); color: var(--blue); }}

  /* Device Preview Toggle (Phone vs Tablet) */
  .device-toggle {{
    display: inline-flex;
    padding: 4px;
    border-radius: 999px;
    background: var(--surface-2);
    border: 0.5px solid var(--border);
    margin-bottom: 18px;
  }}
  .device-toggle button {{
    padding: 6px 14px;
    border-radius: 999px;
    font-size: 12.5px;
    font-weight: 700;
    color: var(--muted);
    transition: all 0.2s ease;
  }}
  .device-toggle button.active {{
    background: linear-gradient(135deg, var(--gold-bright) 0%, var(--gold-deep) 100%);
    color: #090A0D;
  }}
  .device-frame {{
    background: #0A0C10;
    border: 1px solid var(--border);
    border-radius: 26px;
    padding: 16px;
    box-shadow: 0 24px 64px rgba(0, 0, 0, 0.65);
    transition: all 0.35s cubic-bezier(.16,1,.3,1);
    margin: 0 auto;
  }}
  .device-frame.phone {{ max-width: 290px; }}
  .device-frame.tablet {{ max-width: 470px; }}
  .mock-layout {{
    display: grid;
    gap: 12px;
    grid-template-columns: 1fr;
  }}
  .device-frame.tablet .mock-layout {{
    grid-template-columns: 1.15fr 0.85fr;
    align-items: center;
  }}
  .mini-board {{
    aspect-ratio: 1;
    border-radius: 12px;
    overflow: hidden;
    display: grid;
    grid-template-columns: repeat(8, 1fr);
    border: 0.5px solid rgba(255,255,255,0.12);
  }}
  .sq-l {{ background: #E9DEC8; }}
  .sq-d {{ background: #8E6A4C; }}
  .sq-hi {{ box-shadow: inset 0 0 0 99px rgba(10, 132, 255, 0.42); }}
  .mock-side {{
    display: grid;
    gap: 8px;
  }}
  .mock-bar {{
    background: var(--surface-2);
    border-radius: 12px;
    padding: 10px 12px;
    font-size: 12px;
    display: flex;
    justify-content: space-between;
    align-items: center;
  }}
  .mock-bar strong {{ font-variant-numeric: tabular-nums; color: var(--green); }}

  /* Editorial Creator Spotlight Section — Warm Midnight Grandmaster Study */
  .creator-section {{
    padding: 92px 0 14px;
  }}
  .creator-card {{
    position: relative;
    overflow: hidden;
    display: grid;
    grid-template-columns: minmax(320px, 1.15fr) minmax(0, 1fr);
    gap: 44px;
    align-items: center;
    background:
      radial-gradient(circle at 14% 28%, rgba(229, 178, 92, 0.14), transparent 52%),
      linear-gradient(150deg, #101218 0%, #07080C 100%);
    border: 0.5px solid var(--gold-border);
    border-radius: 30px;
    padding: 36px;
    box-shadow: 0 32px 90px rgba(0, 0, 0, 0.72);
  }}
  .creator-portrait-wrap {{
    position: relative;
    border-radius: 22px;
    overflow: hidden;
    aspect-ratio: 4 / 3;
    background: #06070A;
    border: 1px solid rgba(229, 193, 123, 0.30);
    box-shadow: 0 22px 54px rgba(0, 0, 0, 0.78), 0 0 40px rgba(229, 178, 92, 0.08);
  }}
  .creator-portrait-wrap img {{
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: center 36%;
    display: block;
    transition: transform 0.7s cubic-bezier(.16,1,.3,1);
  }}
  .creator-card:hover .creator-portrait-wrap img {{
    transform: scale(1.025);
  }}
  /* Subtle cinema vignette that keeps the warm lamp & foreground chess pieces completely organic */
  .creator-portrait-wrap::after {{
    content: "";
    position: absolute;
    inset: 0;
    pointer-events: none;
    background:
      radial-gradient(ellipse at 54% 46%, rgba(6, 7, 10, 0) 56%, rgba(6, 7, 10, 0.54) 100%),
      linear-gradient(180deg, rgba(6, 7, 10, 0) 76%, rgba(6, 7, 10, 0.52) 100%);
  }}
  .creator-role-label {{
    display: inline-block;
    font-size: 13.5px;
    font-weight: 700;
    color: var(--gold);
    margin-bottom: 10px;
    letter-spacing: 0.02em;
  }}
  .creator-name-main {{
    font-size: clamp(2.15rem, 4.2vw, 3.25rem);
    font-weight: 800;
    line-height: 1.12;
    letter-spacing: -0.025em;
    color: #FFFFFF;
    margin-bottom: 6px;
  }}
  .creator-name-sub {{
    font-size: clamp(1.05rem, 1.8vw, 1.3rem);
    font-weight: 700;
    color: var(--gold);
    letter-spacing: 0.02em;
    margin-bottom: 18px;
  }}
  .creator-bio {{
    font-size: 15.5px;
    color: #B4B4BC;
    line-height: 1.75;
    margin-bottom: 22px;
    max-width: 54ch;
  }}
  .creator-bio strong {{
    color: var(--text);
    font-weight: 700;
  }}
  .creator-stack {{
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
  }}
  .stack-chip {{
    padding: 7px 14px;
    border-radius: 999px;
    font-size: 12.5px;
    font-weight: 700;
    color: var(--text);
    background: rgba(255, 255, 255, 0.05);
    border: 0.5px solid var(--border);
  }}

  /* Download & Developer Section */
  .download-section {{
    padding: 92px 0 64px;
    text-align: center;
  }}
  .download-box {{
    background:
      radial-gradient(ellipse 70% 50% at 50% 0%, rgba(229, 185, 106, 0.12), transparent 68%),
      var(--surface);
    border: 0.5px solid var(--gold-border);
    border-radius: 28px;
    padding: 48px 30px;
    max-width: 840px;
    margin: 0 auto;
    box-shadow: 0 30px 80px rgba(0, 0, 0, 0.6);
  }}
  .download-box h2 {{
    font-size: clamp(1.7rem, 3.4vw, 2.5rem);
    font-weight: 800;
    letter-spacing: -0.025em;
    margin-bottom: 10px;
  }}
  .release-notes {{
    color: var(--muted);
    font-size: 14.5px;
    max-width: 58ch;
    margin: 0 auto 26px;
  }}
  .steps-row {{
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 16px;
    margin-top: 30px;
    text-align: start;
  }}
  .step-item {{
    padding: 16px;
    border-radius: 16px;
    background: rgba(255,255,255,0.03);
    border: 0.5px solid var(--border-soft);
    font-size: 13.5px;
    color: var(--muted);
  }}
  .step-item strong {{
    display: block;
    color: var(--text);
    font-size: 14px;
    margin-bottom: 4px;
  }}

  /* Official Developer Signature & Footer */
  .footer {{
    padding: 44px 0 56px;
    border-top: 0.5px solid var(--border-soft);
    color: var(--muted);
    font-size: 13.5px;
  }}
  .footer-inner {{
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 16px;
  }}
  .dev-credit {{
    display: flex;
    align-items: center;
    gap: 12px;
  }}
  .dev-avatar {{
    width: 48px;
    height: 48px;
    border-radius: 14px;
    object-fit: cover;
    object-position: 64% 22%;
    border: 1px solid var(--gold-border);
    flex-shrink: 0;
  }}
  .dev-credit strong {{ color: #FFFFFF; font-weight: 800; font-size: 15.5px; }}

  /* Reveal Animation */
  .reveal {{ opacity: 1; transform: translateY(0); transition: opacity 0.65s cubic-bezier(.16,1,.3,1), transform 0.65s cubic-bezier(.16,1,.3,1); }}
  .reveal.pre {{ opacity: 0; transform: translateY(18px); }}

  /* Language visibility */
  html[lang="ar"] .en {{ display: none !important; }}
  html[lang="en"] .ar {{ display: none !important; }}

  @media (max-width: 820px) {{
    .nav-links {{ display: none; }}
    .numbers-grid {{ grid-template-columns: repeat(2, minmax(0, 1fr)); }}
    .split {{ grid-template-columns: 1fr; gap: 32px; }}
    .split.reverse .split-visual {{ order: 0; }}
    .creator-card {{ grid-template-columns: 1fr; gap: 28px; padding: 24px; text-align: center; }}
    .creator-portrait-wrap {{ width: 100%; max-width: 460px; margin: 0 auto; }}
    .creator-bio {{ margin-left: auto; margin-right: auto; }}
    .creator-stack {{ justify-content: center; }}
    .steps-row {{ grid-template-columns: 1fr; }}
    .hero {{ padding: 48px 0 24px; }}
    section.chapter {{ padding: 60px 0; }}
  }}
</style>
</head>
<body>
  <header class="nav">
    <div class="container nav-inner">
      <a class="brand" href="#top">
        <span class="brand-mark" aria-hidden="true">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none">
            <path d="M17.5 19H6.5v-1.8c0-1.4 1.1-2.5 2.5-2.5h.5c.3-1.4.1-3.1-.8-4.3l-1.9.8-1-1.8 2.4-2.8c.4-.5 1-.9 1.6-1.1L11 4l1.3 1.4c2.8.4 5 2.8 5.1 5.7 0 1.4-.5 2.8-1.3 3.9h.4c.6 0 1 .4 1 1V19z" fill="#000"/>
          </svg>
        </span>
        <span class="ar">عقل الشطرنج</span>
        <span class="en">ChessMind</span>
      </a>
      <nav class="nav-links" aria-label="Main">
        <a href="#coach"><span class="ar">المدرب الذكي</span><span class="en">AI Coach</span></a>
        <a href="#devices"><span class="ar">الهاتف والتابلت</span><span class="en">Phone &amp; Tablet</span></a>
        <a href="#creator"><span class="ar">المطور</span><span class="en">Creator</span></a>
        <a href="#download"><span class="ar">التحميل</span><span class="en">Download</span></a>
      </nav>
      <div class="nav-actions">
        <button class="lang-btn" id="langToggle" type="button">English</button>
        <a class="nav-cta" href="{dl_href}">
          <span class="ar">تحميل APK</span>
          <span class="en">Get APK</span>
        </a>
      </div>
    </div>
  </header>

  <main id="top">
    <section class="hero">
      <div class="container">
        <h1>
          <span class="ar">درّب عقلك الشطرنجي بهدوء، وبمستوى الأساتذة.</span>
          <span class="en">Train your chess mind, calmly, at master precision.</span>
        </h1>
        <p class="hero-lead">
          <span class="ar">تطبيق شطرنج متكامل للهاتف والتابلت يجمع نواة Rust فائقة السرعة، محرك Stockfish 17، مدرب ذكاء اصطناعي مدمج، و162 درساً تفاعلياً بالعربية والإنجليزية — يعمل أوفلاين بالكامل وبلا أي إعدادات معقدة.</span>
          <span class="en">A refined chess training app for phone and tablet combining a native Rust core, Stockfish 17, a built-in AI coach, and 162 bilingual lessons — 100% offline-first with zero manual setup.</span>
        </p>

        <div class="hero-cta-row">
          <a class="btn-primary" href="{dl_href}">
            <svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/>
            </svg>
            <span class="ar">{dl_label_ar}</span>
            <span class="en">{dl_label_en}</span>
          </a>
          <a class="btn-ghost" href="#coach">
            <span class="ar">استكشف المميزات</span>
            <span class="en">Explore Features</span>
          </a>
        </div>

        <a class="hero-creator-pill" href="#creator">
          <img class="hero-creator-thumb" src="/static/fares_mohamed.jpg?v=2" alt="م. فارس محمد — Fares Mohamed" width="72" height="72" />
          <span class="hero-creator-text">
            <span class="hero-creator-role">
              <span class="ar">تصميم وتطوير رسمي</span>
              <span class="en">Official Designer &amp; Developer</span>
            </span>
            <span class="hero-creator-name">
              <span class="ar">م. فارس محمد · Fares Mohamed</span>
              <span class="en">Eng. Fares Mohamed</span>
            </span>
          </span>
        </a>

        <div class="hero-stage reveal">
          <img src="/static/hero_chess.jpg" alt="ChessMind obsidian walnut chessboard showcase" width="1280" height="720" loading="eager" />
          <div class="stage-caption">
            <span class="live-dot">
              <i></i>
              <span class="ar">النسخة الأحدث جاهزة للتحميل · v{version}</span>
              <span class="en">Latest release ready · v{version}</span>
            </span>
            <span><span class="ar">هاتف أندرويد + تابلت (64-bit &amp; 32-bit)</span><span class="en">Android Phone &amp; Tablet (ARM64 + ARMv7)</span></span>
          </div>
        </div>
      </div>
    </section>

    <section class="numbers">
      <div class="container">
        <div class="numbers-grid reveal">
          <div>
            <div class="num-val">{puzzles_fmt}</div>
            <div class="num-lbl"><span class="ar">لغز تكتيكي متاح</span><span class="en">Tactical Puzzles</span></div>
          </div>
          <div>
            <div class="num-val">{openings_fmt}</div>
            <div class="num-lbl"><span class="ar">وضعية افتتاحية</span><span class="en">Opening Positions</span></div>
          </div>
          <div>
            <div class="num-val">162</div>
            <div class="num-lbl"><span class="ar">درساً تفاعلياً (14 فصلاً)</span><span class="en">Interactive Lessons</span></div>
          </div>
          <div>
            <div class="num-val">48</div>
            <div class="num-lbl"><span class="ar">مقطع تعليق صوتي (عربي + إنجليزي)</span><span class="en">Bilingual Voice Clips</span></div>
          </div>
        </div>
      </div>
    </section>

    <section class="chapter" id="coach">
      <div class="container split reveal">
        <div>
          <h2>
            <span class="ar">مدرب ذكي يشرح «لماذا» وراء كل نقلة.</span>
            <span class="en">An AI coach that explains the “why” behind every move.</span>
          </h2>
          <p>
            <span class="ar">نواة Rust الأصلية تكشف التكتيكات (الشوكة، التثبيت، السيخ، مات الصف الخلفي) خلال جزء من المللي ثانية أوفلاين، ويعمل معها مدرب الذكاء الاصطناعي المدمج مباشرةً بدون الحاجة لإدخال أي مفتاح — مع حرية كاملة لإضافة مفتاحك الخاص (Gemini أو Claude أو OpenAI أو أي مزوّد مخصّص) في أي وقت.</span>
            <span class="en">A native Rust bitboard engine spots forks, pins, skewers, and back-rank tactics offline in sub-millisecond time, paired with a built-in AI Coach that works out of the box — while letting you plug in Gemini, Claude, OpenAI, or any custom endpoint whenever you choose.</span>
          </p>
          <ul class="points">
            <li>
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><polyline points="20 6 9 17 4 12"/></svg>
              <span><span class="ar">وضع التدريب الحي مقابل وضع المباراة بضغطة واحدة، مع زر «أرِني السبب».</span><span class="en">One-tap Coaching Mode vs Match Mode, complete with “Show Why” arrows.</span></span>
            </li>
            <li>
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><polyline points="20 6 9 17 4 12"/></svg>
              <span><span class="ar">أصوات خشب طبيعي عبر Android SoundPool + تعليق صوتي عربي وإنجليزي.</span><span class="en">Zero-latency Android SoundPool wooden SFX + 48 Arabic &amp; English voice clips.</span></span>
            </li>
            <li>
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><polyline points="20 6 9 17 4 12"/></svg>
              <span><span class="ar">استيراد مبارياتك من Chess.com وLichess لاكتشاف أقوى وأضعف افتتاحياتك وخصومك.</span><span class="en">Import your Chess.com &amp; Lichess games for opening impact, rivals &amp; best wins.</span></span>
            </li>
          </ul>
        </div>

        <div class="split-visual">
          <div class="demo-panel">
            <div class="demo-header">
              <div class="demo-title">
                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#E5C17B" stroke-width="2"><path d="M12 3l1.9 5.8L20 11l-6.1 2.2L12 19l-1.9-5.8L4 11l6.1-2.2z"/></svg>
                <span class="ar">جرّب تفاعل المدرب</span>
                <span class="en">Interactive Coach Preview</span>
              </div>
              <span class="demo-badge">Stockfish 17 + AI</span>
            </div>
            <div class="demo-pills" role="tablist">
              <button class="demo-pill active" data-demo="0" type="button"><span class="ar">لماذا هذه النقلة رائعة؟</span><span class="en">Why is this brilliant?</span></button>
              <button class="demo-pill" data-demo="1" type="button"><span class="ar">أين كان الخطأ؟</span><span class="en">Where was the blunder?</span></button>
              <button class="demo-pill" data-demo="2" type="button"><span class="ar">ما الخطة القادمة؟</span><span class="en">Best next plan?</span></button>
            </div>
            <div class="demo-reply" id="demoReply"></div>
          </div>
        </div>
      </div>
    </section>

    <section class="chapter" id="devices">
      <div class="container split reverse reveal">
        <div>
          <h2>
            <span class="ar">مصمّم ببساطة iOS للهاتف والتابلت معاً.</span>
            <span class="en">Minimalistic iOS craft, tuned for phone and tablet alike.</span>
          </h2>
          <p>
            <span class="ar">واجهة هادئة بدون تعقيد أو أزرار مزدحمة: تخطيط انسيابي بيد واحدة على الهاتف، وشاشة قيادة منقسمة على التابلت. مع قاعدة SQLite محلية خفيفة، ووضع الأداء الفائق للحفاظ على سلاسة 60 إطاراً في الثانية حتى على الأجهزة اللوحية الاقتصادية.</span>
            <span class="en">Calm, uncluttered navigation: effortless one-hand layout on phone and a split analysis cockpit on tablet. Powered by an indexed local SQLite store and Ultra Performance Mode for steady 60fps even on budget tablets.</span>
          </p>
          <ul class="points">
            <li>
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><polyline points="20 6 9 17 4 12"/></svg>
              <span><span class="ar">حساب بريد وكلمة مرور لمزامنة تقدمك بين أجهزتك، أو ابدأ فوراً كضيف.</span><span class="en">Email + password cloud sync across devices, or jump in immediately as a guest.</span></span>
            </li>
            <li>
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><polyline points="20 6 9 17 4 12"/></svg>
              <span><span class="ar">تحوّل فوري للأوفلاين بدون أي انتظار عند انقطاع الإنترنت.</span><span class="en">Instant zero-wait offline failover whenever you lose connectivity.</span></span>
            </li>
          </ul>
        </div>

        <div class="split-visual" style="text-align:center;">
          <div class="device-toggle" role="tablist">
            <button class="active" data-device="tablet" type="button"><span class="ar">تابلت 10 بوصة</span><span class="en">10" Tablet</span></button>
            <button data-device="phone" type="button"><span class="ar">هاتف</span><span class="en">Phone</span></button>
          </div>
          <div class="device-frame tablet" id="deviceFrame">
            <div class="mock-layout">
              <div class="mini-board" id="miniBoard" aria-hidden="true"></div>
              <div class="mock-side">
                <div class="mock-bar">
                  <span>Stockfish 17</span>
                  <strong>+1.8</strong>
                </div>
                <div class="mock-bar">
                  <span><span class="ar">الافتتاح</span><span class="en">Opening</span></span>
                  <span style="color:var(--blue);font-weight:700;">C50 Italian</span>
                </div>
                <div class="mock-bar">
                  <span><span class="ar">وضع التدريب</span><span class="en">Coaching</span></span>
                  <span style="color:var(--green);font-weight:700;">★ Best</span>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>

    <section class="creator-section" id="creator">
      <div class="container">
        <div class="creator-card reveal">
          <div class="creator-portrait-wrap">
            <img src="/static/fares_mohamed.jpg?v=2" alt="المهندس فارس محمد — مطور ومصمم تطبيق ChessMind" width="680" height="850" loading="lazy" />
          </div>
          <div>
            <span class="creator-role-label">
              <span class="ar">المصمّم والمطوّر الرسمي لتطبيق ChessMind</span>
              <span class="en">Official Designer &amp; Developer of ChessMind</span>
            </span>
            <h2 class="creator-name-main">
              <span class="ar">م. فارس محمد</span>
              <span class="en">Eng. Fares Mohamed</span>
            </h2>
            <div class="creator-name-sub">
              <span class="ar">Fares Mohamed · Software Engineer</span>
              <span class="en">م. فارس محمد · مهندس برمجيات</span>
            </div>
            <p class="creator-bio">
              <span class="ar">صمّم وطوّر تطبيق <strong>ChessMind</strong> بالكامل ليقدّم للاعبي الشطرنج تجربة تدريب احترافية هادئة وبسيطة دون أي تعقيد. يجمع المشروع بين سلاسة واجهة Flutter، سرعة نواة Rust الأصلية، قوة محرك Stockfish 17، ومدرب ذكاء اصطناعي مدمج يعمل بسلاسة على الهاتف والتابلت أونلاين وأوفلاين.</span>
              <span class="en">Designed and engineered <strong>ChessMind</strong> from the ground up to deliver a calm, master-grade chess training experience without clutter. Combining fluid Flutter craftsmanship, a native Rust FFI core, Stockfish 17, and a built-in AI Coach — engineered for both phone and tablet, offline and online.</span>
            </p>
            <div class="creator-stack">
              <span class="stack-chip">Flutter &amp; Dart</span>
              <span class="stack-chip">Rust Native FFI</span>
              <span class="stack-chip">Stockfish 17</span>
              <span class="stack-chip">AI Coach · Qwen3.8</span>
            </div>
          </div>
        </div>
      </div>
    </section>

    <section class="download-section" id="download">
      <div class="container">
        <div class="download-box reveal">
          <h2>
            <span class="ar">حمّل آخر إصدار من ChessMind الآن</span>
            <span class="en">Download the latest ChessMind release</span>
          </h2>
          <p class="release-notes">
            <span class="ar">الإصدار <strong>v{version}</strong>{(' · ' + updated_at) if updated_at else ''} — {notes_ar}</span>
            <span class="en">Version <strong>v{version}</strong>{(' · ' + updated_at) if updated_at else ''} — {notes_en}</span>
          </p>
          <a class="btn-primary" href="{dl_href}">
            <svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/>
            </svg>
            <span class="ar">{dl_label_ar}</span>
            <span class="en">{dl_label_en}</span>
          </a>

          <div class="steps-row">
            <div class="step-item">
              <strong><span class="ar">1. حمّل ملف APK</span><span class="en">1. Download APK</span></strong>
              <span class="ar">اضغط على زر التحميل أعلاه لتحصل دائماً على أحدث نسخة موقّعة مباشرةً.</span>
              <span class="en">Tap download above to always get the newest signed release directly.</span>
            </div>
            <div class="step-item">
              <strong><span class="ar">2. ثبّت التطبيق</span><span class="en">2. Install on Android</span></strong>
              <span class="ar">افتح الملف واسمح بالتثبيت من المتصفح على هاتفك أو التابلت.</span>
              <span class="en">Open the file and allow browser installation on your phone or tablet.</span>
            </div>
            <div class="step-item">
              <strong><span class="ar">3. ابدأ التدريب فوراً</span><span class="en">3. Start Playing</span></strong>
              <span class="ar">اربط Chess.com أو Lichess أو ابدأ كضيف مع اتصال ومزامنة تلقائية.</span>
              <span class="en">Link Chess.com or Lichess, or jump in instantly as a synced guest.</span>
            </div>
          </div>
        </div>
      </div>
    </section>
  </main>

  <footer class="footer">
    <div class="container footer-inner">
      <div class="dev-credit">
        <img class="dev-avatar" src="/static/fares_mohamed.jpg?v=2" alt="م. فارس محمد" width="92" height="92" loading="lazy" />
        <div>
          <div>
            <span class="ar">المصمّم والمطوّر الرسمي: </span>
            <span class="en">Official Designer &amp; Developer: </span>
            <strong><span class="ar">م. فارس محمد (Fares Mohamed)</span><span class="en">Eng. Fares Mohamed</span></strong>
          </div>
          <div style="font-size:12.5px;margin-top:2px;">
            <span class="ar">ChessMind — صُمم وطُوّر بعناية للاعبي الشطرنج على أندرويد.</span>
            <span class="en">ChessMind — Designed &amp; engineered with precision for Android chess players.</span>
          </div>
        </div>
      </div>
      <div style="font-size:13px;color:var(--text);font-weight:600;">chess.digitbox.tech · v{version}</div>
    </div>
  </footer>

<script>
(() => {{
  const htmlEl = document.documentElement;
  const langBtn = document.getElementById('langToggle');
  let lang = 'ar';

  const demos = [
    {{
      tagClass: 'brilliant',
      tag: '!!',
      move: '14. Nxe5!!',
      ar: 'تضحية تكتيكية دقيقة! إزالة بيدق الوسط تفتح عمود الملك وتُجبر الأسود على الاختيار بين خسارة الرخ أو تلقّي مات على الصف الخلفي.',
      en: 'Sharp tactical strike! Capturing on e5 rips open the e-file and forces Black to choose between losing the rook or facing a back-rank checkmate.'
    }},
    {{
      tagClass: 'blunder',
      tag: '??',
      move: '19... Qe7??',
      ar: 'هذه النقلة تترك مربع f7 والحصان على c6 تحت ضغط مزدوج. كانت النقلة الأهدأ Bd7 تحافظ على توازن الموقف بالكامل.',
      en: 'This move leaves f7 and the c6 knight exposed to a double attack. The calmer Bd7 keeps the position completely balanced.'
    }},
    {{
      tagClass: 'best',
      tag: '★',
      move: '22. Rad1',
      ar: 'الخطة الأفضل الآن هي مضاعفة الأرخاخ على العمود المفتوح d ثم دفع البيدق c4 لانتزاع السيطرة الدائمة على المركز.',
      en: 'Best plan: double rooks on the open d-file, then play c4 to claim lasting control over the central dark squares.'
    }}
  ];

  let activeDemo = 0;
  const demoReply = document.getElementById('demoReply');
  function renderDemo() {{
    const d = demos[activeDemo];
    demoReply.innerHTML =
      '<div class="demo-move-row"><span class="move-tag ' + d.tagClass + '">' + d.tag + '</span><strong>' + d.move + '</strong></div>' +
      '<div>' + (lang === 'ar' ? d.ar : d.en) + '</div>';
  }}

  document.querySelectorAll('.demo-pill').forEach(btn => {{
    btn.addEventListener('click', () => {{
      document.querySelectorAll('.demo-pill').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      activeDemo = Number(btn.dataset.demo || 0);
      renderDemo();
    }});
  }});

  langBtn.addEventListener('click', () => {{
    lang = lang === 'ar' ? 'en' : 'ar';
    htmlEl.lang = lang;
    htmlEl.dir = lang === 'ar' ? 'rtl' : 'ltr';
    langBtn.textContent = lang === 'ar' ? 'English' : 'عربي';
    renderDemo();
  }});

  // Build crisp 8x8 preview board
  const board = document.getElementById('miniBoard');
  for (let r = 0; r < 8; r++) {{
    for (let c = 0; c < 8; c++) {{
      const sq = document.createElement('div');
      sq.className = (r + c) % 2 === 0 ? 'sq-l' : 'sq-d';
      if ((r === 4 && c === 4) || (r === 6 && c === 4)) sq.classList.add('sq-hi');
      board.appendChild(sq);
    }}
  }}

  // Phone vs Tablet live toggle
  const frame = document.getElementById('deviceFrame');
  document.querySelectorAll('.device-toggle button').forEach(btn => {{
    btn.addEventListener('click', () => {{
      document.querySelectorAll('.device-toggle button').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      frame.className = 'device-frame ' + btn.dataset.device;
    }});
  }});

  // Subtle scroll reveal
  if ('IntersectionObserver' in window && !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {{
    const io = new IntersectionObserver((entries) => {{
      entries.forEach(e => {{
        if (e.isIntersecting) {{ e.target.classList.remove('pre'); io.unobserve(e.target); }}
      }});
    }}, {{ threshold: 0.12 }});
    document.querySelectorAll('.reveal').forEach(el => {{ el.classList.add('pre'); io.observe(el); }});
  }}

  renderDemo();
}})();
</script>
</body>
</html>"""
