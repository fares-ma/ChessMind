"""Editorial Pure Lotus bilingual (AR/EN) product page for ChessMind (chess.digitbox.tech)."""

from __future__ import annotations

import html
import json
import os
from typing import Any


def _probe_edition_file(
    path: str,
    *,
    default_filename: str,
    default_abi: str,
    default_download_path: str,
    default_summary_ar: str,
    default_summary_en: str,
    raw_override: dict[str, Any] | None = None,
) -> dict[str, Any]:
    raw = raw_override if isinstance(raw_override, dict) else {}
    has_file = bool(path) and os.path.isfile(path)
    size_bytes = os.path.getsize(path) if has_file else 0
    size_mb = f"{size_bytes / (1024 * 1024):.1f}" if has_file and size_bytes > 0 else ""
    filename = str(raw.get("filename") or default_filename).strip() or default_filename
    abi = str(raw.get("abi") or default_abi).strip() or default_abi
    raw_dl = str(raw.get("download_path") or default_download_path).strip()
    if (raw_dl.startswith("/") and not raw_dl.startswith("//")) or raw_dl.startswith("https://"):
        download_path = raw_dl
    else:
        download_path = default_download_path
    summary_ar = str(raw.get("summary_ar") or default_summary_ar).strip() or default_summary_ar
    summary_en = str(raw.get("summary_en") or default_summary_en).strip() or default_summary_en
    return {
        "available": has_file,
        "filename": filename,
        "size_bytes": size_bytes,
        "size_mb": size_mb,
        "abi": abi,
        "download_path": download_path,
        "summary_ar": summary_ar,
        "summary_en": summary_en,
    }


def load_release_metadata(
    apk_path: str,
    meta_path: str,
    *,
    apk_full_path: str = "",
    apk_lite_path: str = "",
) -> dict[str, Any]:
    """Reads live APK metadata dynamically so every new APK upload auto-updates the site."""
    meta: dict[str, Any] = {
        "version": "8.9.0",
        "version_code": 17,
        "updated_at": "",
        "filename": "ChessMind-v8.9-Full-arm64.apk",
        "notes_ar": "نسخة ChessMind v8.9 الكاملة: باقة صوتية عربية فصحى مشكّلة وإنجليزية أمريكية (120 مقطعاً أوفلاين)، لوبي متصلين الآن، الأصدقاء والأندية ولوحة المتصدرين، شطرنج فيشر العشوائي (Chess960)، وثيم/لوجو أزرق كامل.",
        "notes_en": "ChessMind v8.9: Expanded Studio Arabic (MSA) & US English offline voice pack (120 clips), live Who's Online lobby, Friends/Clubs/Leaderboards, Chess960, and full Blue theme & app icon.",
    }
    raw_editions: dict[str, Any] = {}
    resolved_meta_path = meta_path
    if not os.path.isfile(resolved_meta_path):
        bundled_meta = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "release_meta.json"))
        if os.path.isfile(bundled_meta):
            resolved_meta_path = bundled_meta
    if os.path.isfile(resolved_meta_path):
        try:
            with open(resolved_meta_path, "r", encoding="utf-8") as fh:
                raw = json.load(fh)
            if isinstance(raw, dict):
                for key in ("version", "updated_at", "filename", "notes_ar", "notes_en"):
                    val = raw.get(key)
                    if isinstance(val, str) and val.strip():
                        meta[key] = val.strip()
                vc = raw.get("version_code")
                if isinstance(vc, int) and vc > 0:
                    meta["version_code"] = vc
                if isinstance(raw.get("editions"), dict):
                    raw_editions = raw["editions"]
        except Exception:
            pass

    resolved_full = apk_full_path.strip() or apk_path
    full_info = _probe_edition_file(
        resolved_full,
        default_filename=meta["filename"],
        default_abi="arm64-v8a",
        default_download_path="/download/chessmind-full.apk",
        default_summary_ar="Stockfish 19 Big NNUE للأجهزة القوية",
        default_summary_en="Stockfish 19 Big NNUE for modern 64-bit phones",
        raw_override=raw_editions.get("full") if isinstance(raw_editions.get("full"), dict) else None,
    )
    lite_info = _probe_edition_file(
        apk_lite_path.strip(),
        default_filename=f"ChessMind-v{meta['version']}-Lite.apk",
        default_abi="arm64-v8a / armeabi-v7a",
        default_download_path="/download/chessmind-lite.apk",
        default_summary_ar="نسخة خفيفة (~50 MB) للأجهزة والتابلت الضعيفة",
        default_summary_en="Compact (~50 MB) for older devices & tablets",
        raw_override=raw_editions.get("lite") if isinstance(raw_editions.get("lite"), dict) else None,
    )

    has_apk = full_info["available"] or (bool(apk_path) and os.path.isfile(apk_path))
    meta["has_apk"] = has_apk
    meta["size_mb"] = full_info["size_mb"]
    meta["editions"] = {
        "full": full_info,
        "lite": lite_info,
    }
    return meta


def render_landing_html(
    *,
    puzzles_count: int,
    openings_count: int,
    release: dict[str, Any],
) -> str:
    version = html.escape(str(release.get("version", "8.9.0")))
    size_mb = html.escape(str(release.get("size_mb", "")))
    updated_at = html.escape(str(release.get("updated_at", "")))
    notes_ar = html.escape(str(release.get("notes_ar", "")))
    notes_en = html.escape(str(release.get("notes_en", "")))
    has_apk = bool(release.get("has_apk", False))

    puzzles_fmt = f"{max(puzzles_count, 181309):,}"
    openings_fmt = f"{max(openings_count, 983404):,}"

    editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
    full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
    lite_ed = editions.get("lite") if isinstance(editions.get("lite"), dict) else {}
    has_lite = bool(lite_ed.get("available"))
    lite_size = html.escape(str(lite_ed.get("size_mb", "")))
    lite_href = html.escape(str(lite_ed.get("download_path") or "/download/chessmind-lite.apk"))

    dl_label_ar = (
        f"تحميل النسخة الكاملة (Full) · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"تحميل النسخة الكاملة (Full) · v{version}"
    )
    dl_label_en = (
        f"Download Full Edition · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"Download Full Edition · v{version}"
    )
    lite_label_ar = (
        f"النسخة الخفيفة (Lite) · {lite_size} MB"
        if lite_size
        else "النسخة الخفيفة (Lite · للأجهزة الضعيفة)"
    )
    lite_label_en = (
        f"Download Lite Edition · {lite_size} MB"
        if lite_size
        else "Download Lite Edition (Low-RAM)"
    )
    dl_href = "/download/chessmind-latest.apk" if has_apk else "#download"
    dl_btn_style = "" if has_apk else ' style="opacity:0.65;" aria-disabled="true"'

    knight_svg = (
        '<svg width="22" height="22" viewBox="0 0 256 256" fill="none" aria-hidden="true">'
        '<path d="M113,34 L99.5,52 L103,71 L113,62.5 Z M143,34 L156.5,52 L153,71 L143,62.5 Z '
        'M98,84 L116,102 L121.5,148 L115,148 L115,141 L98,110 Z '
        'M158,84 L140,102 L134.5,148 L141,148 L141,141 L158,110 Z '
        'M115,155 L141,155 L136,166.5 L120,166.5 Z '
        'M103.5,129 L85,179 L100,194 L84,206.5 L84,211 L172,211 L172,206.5 L156,194 '
        'L171,179 L152.5,129 L146.5,141 L146.5,159 L133.5,172 L131.5,198 L124.5,198 '
        'L122.5,172 L109.5,159 L109.5,141 Z" fill="currentColor"/>'
        '<path d="M128,29 Q129.5,74.5 146.5,78 Q129.5,81.5 128,127 Q126.5,81.5 109.5,78 Q126.5,74.5 128,29 Z" fill="#E0A614"/>'
        '<path d="M82,217.5 L174,217.5 L178,226.5 L78,226.5 Z" fill="#E0A614"/>'
        "</svg>"
    )

    dl_icon_svg = (
        '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
        'stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/>'
        "</svg>"
    )

    lite_cta_html = (
        f"""
            <a class="btn-secondary" href="{lite_href}">
              {dl_icon_svg}
              <span class="ar">{lite_label_ar}</span>
              <span class="en">{lite_label_en}</span>
            </a>"""
        if has_lite
        else ""
    )

    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="theme-color" content="#0B0C0F" />
<meta name="author" content="Fares Mohamed — فارس محمد" />
<meta name="description" content="ChessMind — تطبيق تدريب الشطرنج الهادئ للهاتف والتابلت. معايرة ومزامنة تلقائية مع Chess.com وLichess، سلم تفاعلي من 14 مرحلة، ومحرك Stockfish NNUE + Rust يعمل أوفلاين بالكامل. تصميم وتطوير م. فارس محمد." />
<meta property="og:title" content="ChessMind — عقل الشطرنج | م. فارس محمد" />
<meta property="og:description" content="تدرّب من مستواك الحقيقي، لا من الصفر. 162 درساً تفاعلياً، {puzzles_fmt} لغزاً أوفلاين، {openings_fmt} وضعية افتتاح، ومحرك Stockfish 19 Full Big NNUE." />
<meta property="og:image" content="https://chess.digitbox.tech/static/hero_chess.jpg" />
<meta property="og:type" content="website" />
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 256 256'%3E%3Crect width='256' height='256' rx='60' fill='%23121418'/%3E%3Cpath d='M113,34L99.5,52L103,71L113,62.5ZM143,34L156.5,52L153,71L143,62.5ZM98,84L116,102L121.5,148L115,148L115,141L98,110ZM158,84L140,102L134.5,148L141,148L141,141L158,110ZM115,155L141,155L136,166.5L120,166.5ZM103.5,129L85,179L100,194L84,206.5L84,211L172,211L172,206.5L156,194L171,179L152.5,129L146.5,141L146.5,159L133.5,172L131.5,198L124.5,198L122.5,172L109.5,159L109.5,141Z' fill='%23F5F6F8'/%3E%3Cpath d='M128,29Q129.5,74.5 146.5,78Q129.5,81.5 128,127Q126.5,81.5 109.5,78Q126.5,74.5 128,29Z' fill='%23E0A614'/%3E%3Cpath d='M82,217.5L174,217.5L178,226.5L78,226.5Z' fill='%23E0A614'/%3E%3C/svg%3E" />
<title>ChessMind — عقل الشطرنج | م. فارس محمد</title>
<link rel="preconnect" href="https://fonts.googleapis.com" />
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,500;12..96,700;12..96,800&family=Geist:wght@400;500;600;700&family=Readex+Pro:wght@300;400;500;600;700&display=swap" rel="stylesheet" />
<style>
  :root {{
    color-scheme: dark;
    --bg: #0B0C0F;
    --surface: #12141A;
    --surface-2: #191C24;
    --line: #232732;
    --line-strong: #343A49;
    --ink: #F4F5F8;
    --body: #C8CDD8;
    --muted: #8E95A5;
    --on-ink: #0B0C0F;
    --emerald: #34D399;
    --amber: #E0B263;
    --coral: #FB7185;
  }}

  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html {{
    scroll-behavior: smooth;
    background: var(--bg);
    scrollbar-color: #2B303D #0B0C0F;
    scrollbar-width: thin;
  }}
  ::-webkit-scrollbar {{ width: 8px; height: 8px; }}
  ::-webkit-scrollbar-track {{ background: var(--bg); }}
  ::-webkit-scrollbar-thumb {{ background: #2B303D; border-radius: 99px; }}
  ::selection {{ background: #F4F5F8; color: #0B0C0F; }}

  body {{
    font-family: "Readex Pro", "Geist", sans-serif;
    background: var(--bg);
    color: var(--body);
    font-size: 16px;
    line-height: 1.7;
    -webkit-font-smoothing: antialiased;
    text-rendering: optimizeLegibility;
    overflow-x: hidden;
  }}
  html[lang="en"] body {{
    font-family: "Geist", "Readex Pro", sans-serif;
  }}
  html[lang="en"] h1,
  html[lang="en"] h2,
  html[lang="en"] .brand-title {{
    font-family: "Bricolage Grotesque", "Geist", sans-serif;
  }}

  a {{
    color: inherit;
    text-decoration: none;
    text-underline-offset: 4px;
  }}
  button {{
    font: inherit;
    color: inherit;
    background: none;
    border: 0;
    cursor: pointer;
  }}
  :focus-visible {{
    outline: 2px solid var(--ink);
    outline-offset: 3px;
    border-radius: 8px;
  }}

  .wrap {{
    width: 100%;
    max-width: 1120px;
    margin: 0 auto;
    padding: 0 28px;
  }}

  /* Top Navigation */
  .topbar {{
    position: sticky;
    top: 0;
    z-index: 30;
    background: rgba(11, 12, 15, 0.88);
    backdrop-filter: blur(14px);
    -webkit-backdrop-filter: blur(14px);
    border-bottom: 1px solid var(--line);
  }}
  .topbar-inner {{
    height: 68px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 20px;
  }}
  .brand {{
    display: inline-flex;
    align-items: center;
    gap: 11px;
    color: var(--ink);
  }}
  .brand-mark {{
    width: 38px;
    height: 38px;
    border-radius: 10px;
    background: #121418;
    color: #F5F6F8;
    border: 1px solid rgba(255, 255, 255, 0.16);
    display: grid;
    place-items: center;
    flex-shrink: 0;
  }}
  .brand-title {{
    font-weight: 700;
    font-size: 17px;
    letter-spacing: -0.02em;
    white-space: nowrap;
  }}
  .nav-links {{
    display: flex;
    align-items: center;
    gap: 28px;
    font-size: 14px;
    color: var(--muted);
  }}
  .nav-links a {{ transition: color 0.16s ease; }}
  .nav-links a:hover {{ color: var(--ink); }}
  .nav-actions {{
    display: flex;
    align-items: center;
    gap: 10px;
  }}
  .lang-switch {{
    padding: 7px 14px;
    border-radius: 999px;
    border: 1px solid var(--line);
    background: var(--surface);
    color: var(--ink);
    font-size: 12.5px;
    font-weight: 600;
    white-space: nowrap;
    transition: border-color 0.16s ease, background 0.16s ease;
  }}
  .lang-switch:hover {{
    border-color: var(--line-strong);
    background: var(--surface-2);
  }}
  .top-dl {{
    padding: 8px 18px;
    border-radius: 999px;
    background: var(--ink);
    color: var(--on-ink);
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
    transition: opacity 0.16s ease;
  }}
  .top-dl:hover {{ opacity: 0.9; }}

  /* First Viewport: Asymmetric Editorial Split */
  .hero {{
    padding: 76px 0 72px;
  }}
  .hero-grid {{
    display: grid;
    grid-template-columns: 1.02fr 0.98fr;
    gap: 52px;
    align-items: center;
  }}
  .hero h1 {{
    color: var(--ink);
    font-size: clamp(2.25rem, 4.4vw, 3.55rem);
    font-weight: 700;
    line-height: 1.14;
    letter-spacing: -0.03em;
    text-wrap: balance;
    max-width: 15ch;
    margin-bottom: 20px;
  }}
  .hero-lead {{
    font-size: 1.06rem;
    line-height: 1.75;
    color: var(--body);
    max-width: 54ch;
    margin-bottom: 30px;
  }}
  .cta-group {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    margin-bottom: 22px;
  }}
  .btn-download {{
    display: inline-flex;
    align-items: center;
    gap: 10px;
    padding: 15px 28px;
    border-radius: 999px;
    background: var(--ink);
    color: var(--on-ink);
    font-size: 15px;
    font-weight: 700;
    box-shadow: 0 14px 34px rgba(0, 0, 0, 0.45);
    transition: transform 0.22s cubic-bezier(0.16, 1, 0.3, 1), opacity 0.16s ease;
  }}
  .btn-download:hover {{
    transform: translateY(-2px);
    opacity: 0.94;
  }}
  .btn-secondary {{
    display: inline-flex;
    align-items: center;
    padding: 14px 22px;
    border-radius: 999px;
    border: 1px solid var(--line);
    color: var(--ink);
    font-size: 14.5px;
    font-weight: 500;
    transition: border-color 0.16s ease, background 0.16s ease;
  }}
  .btn-secondary:hover {{
    border-color: var(--line-strong);
    background: var(--surface);
  }}
  .hero-meta {{
    font-size: 13px;
    color: var(--muted);
    font-variant-numeric: tabular-nums;
    display: flex;
    flex-wrap: wrap;
    gap: 8px 16px;
  }}
  .hero-meta span {{
    display: inline-flex;
    align-items: center;
    gap: 7px;
  }}
  .status-dot {{
    width: 7px;
    height: 7px;
    border-radius: 99px;
    background: var(--emerald);
    display: inline-block;
  }}

  /* Hero Visual Plate: Studio Photograph + Live Coach Strip */
  .hero-plate {{
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: 22px;
    overflow: hidden;
    box-shadow: 0 28px 68px rgba(0, 0, 0, 0.62);
  }}
  .hero-photo {{
    width: 100%;
    height: auto;
    aspect-ratio: 16 / 9;
    object-fit: cover;
    display: block;
    background: #050608;
  }}
  .coach-workbench {{
    padding: 20px 22px 22px;
    border-top: 1px solid var(--line);
  }}
  .workbench-bar {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    margin-bottom: 14px;
  }}
  .move-tabs {{
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }}
  .move-tab {{
    padding: 6px 13px;
    border-radius: 999px;
    border: 1px solid var(--line);
    background: var(--bg);
    color: var(--muted);
    font-size: 12.5px;
    font-weight: 600;
    font-variant-numeric: tabular-nums;
    direction: ltr;
    unicode-bidi: isolate;
    transition: color 0.16s ease, background 0.16s ease, border-color 0.16s ease;
  }}
  .move-tab:hover {{
    color: var(--ink);
    border-color: var(--line-strong);
  }}
  .move-tab.active {{
    background: var(--ink);
    color: var(--on-ink);
    border-color: var(--ink);
  }}
  .workbench-note {{
    font-size: 14px;
    line-height: 1.68;
    color: var(--body);
    min-height: 74px;
  }}
  .workbench-verdict {{
    display: inline-block;
    font-weight: 700;
    margin-bottom: 4px;
  }}
  .workbench-verdict.good {{ color: var(--emerald); }}
  .workbench-verdict.warn {{ color: var(--coral); }}
  .workbench-verdict.calm {{ color: var(--amber); }}

  /* Passage 2: Editorial Ruled Architecture Ledger (No Bento Cards) */
  .ledger-section {{
    padding: 84px 0 72px;
    border-top: 1px solid var(--line);
  }}
  .ledger-intro {{
    max-width: 62ch;
    margin-bottom: 44px;
  }}
  .ledger-intro h2 {{
    color: var(--ink);
    font-size: clamp(1.75rem, 3.2vw, 2.5rem);
    font-weight: 700;
    line-height: 1.2;
    letter-spacing: -0.025em;
    text-wrap: balance;
    margin-bottom: 14px;
  }}
  .ledger-intro p {{
    color: var(--muted);
    font-size: 1rem;
    max-width: 60ch;
  }}
  .ledger {{
    border-top: 1px solid var(--line);
  }}
  .ledger-row {{
    display: grid;
    grid-template-columns: 270px 1fr 170px;
    gap: 28px;
    padding: 28px 0;
    border-bottom: 1px solid var(--line);
    align-items: baseline;
  }}
  .ledger-row h3 {{
    color: var(--ink);
    font-size: 1.08rem;
    font-weight: 600;
    line-height: 1.4;
  }}
  .ledger-row p {{
    color: var(--body);
    font-size: 0.96rem;
    line-height: 1.72;
    max-width: 64ch;
  }}
  .ledger-spec {{
    text-align: end;
    font-size: 13px;
    color: var(--muted);
    font-variant-numeric: tabular-nums;
    font-weight: 500;
  }}

  /* Passage 3: Creator Portrait & Craft Note (Full Natural 5:4 Composition — Zero Cropping!) */
  .creator-section {{
    padding: 88px 0;
    border-top: 1px solid var(--line);
  }}
  .creator-grid {{
    display: grid;
    grid-template-columns: 1.08fr 0.92fr;
    gap: 54px;
    align-items: center;
  }}
  .portrait-frame {{
    border-radius: 20px;
    overflow: hidden;
    border: 1px solid rgba(255, 255, 255, 0.11);
    background: #08090C;
    box-shadow: 0 26px 64px rgba(0, 0, 0, 0.62);
  }}
  .portrait-frame img {{
    width: 100%;
    height: auto;
    display: block;
  }}
  .creator-copy h2 {{
    color: var(--ink);
    font-size: clamp(1.85rem, 3.2vw, 2.55rem);
    font-weight: 700;
    line-height: 1.18;
    letter-spacing: -0.025em;
    margin-bottom: 6px;
  }}
  .creator-sub {{
    font-size: 14.5px;
    color: var(--amber);
    font-weight: 500;
    margin-bottom: 20px;
  }}
  .creator-copy p {{
    font-size: 1rem;
    line-height: 1.8;
    color: var(--body);
    max-width: 56ch;
    margin-bottom: 22px;
  }}
  .colophon {{
    padding-top: 18px;
    border-top: 1px solid var(--line);
    font-size: 13px;
    color: var(--muted);
    letter-spacing: 0.01em;
  }}

  /* Passage 4: Anchored Download Close */
  .download-close {{
    padding: 88px 0 92px;
    border-top: 1px solid var(--line);
    background: var(--surface);
  }}
  .download-inner {{
    display: grid;
    grid-template-columns: 1.1fr 0.9fr;
    gap: 48px;
    align-items: start;
  }}
  .download-inner h2 {{
    color: var(--ink);
    font-size: clamp(1.8rem, 3.3vw, 2.6rem);
    font-weight: 700;
    line-height: 1.18;
    letter-spacing: -0.025em;
    text-wrap: balance;
    margin-bottom: 14px;
  }}
  .download-notes {{
    font-size: 0.98rem;
    color: var(--body);
    max-width: 56ch;
    margin-bottom: 26px;
    line-height: 1.72;
  }}
  .install-steps {{
    list-style: none;
    border-top: 1px solid var(--line);
  }}
  .install-steps li {{
    padding: 16px 0;
    border-bottom: 1px solid var(--line);
    font-size: 14px;
    color: var(--body);
    display: flex;
    justify-content: space-between;
    gap: 16px;
  }}
  .install-steps strong {{
    color: var(--ink);
    font-weight: 600;
    flex-shrink: 0;
  }}

  /* Footer */
  .footer {{
    border-top: 1px solid var(--line);
    padding: 28px 0 36px;
    font-size: 13px;
    color: var(--muted);
  }}
  .footer-inner {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
  }}
  .footer-author {{
    display: inline-flex;
    align-items: center;
    gap: 11px;
  }}
  .footer-avatar {{
    width: 34px;
    height: 34px;
    border-radius: 999px;
    object-fit: cover;
    object-position: 64% 22%;
    border: 1px solid var(--line-strong);
  }}

  html[lang="ar"] .en {{ display: none !important; }}
  html[lang="en"] .ar {{ display: none !important; }}

  @media (max-width: 880px) {{
    .nav-links {{ display: none; }}
    .hero {{ padding: 48px 0 52px; }}
    .hero-grid,
    .creator-grid,
    .download-inner {{
      grid-template-columns: 1fr;
      gap: 34px;
    }}
    .ledger-row {{
      grid-template-columns: 1fr;
      gap: 8px;
      padding: 22px 0;
    }}
    .ledger-spec {{ text-align: start; }}
    .install-steps li {{
      flex-direction: column;
      gap: 4px;
    }}
  }}
  @media (max-width: 520px) {{
    .wrap {{ padding: 0 18px; }}
    .topbar-inner {{ gap: 10px; }}
    .brand {{ gap: 8px; }}
    .brand-mark {{ width: 30px; height: 30px; }}
    .brand-title {{ font-size: 15px; }}
    .nav-actions {{ gap: 7px; }}
    .lang-switch {{ padding: 6px 11px; font-size: 12px; }}
    .top-dl {{ padding: 7px 13px; font-size: 12px; }}
  }}
</style>
</head>
<body>
  <header class="topbar">
    <div class="wrap topbar-inner">
      <a class="brand" href="#top">
        <span class="brand-mark">{knight_svg}</span>
        <span class="brand-title">
          <span class="ar">عقل الشطرنج</span>
          <span class="en">ChessMind</span>
        </span>
      </a>
      <nav class="nav-links" aria-label="Primary">
        <a href="#system"><span class="ar">كيف يعمل</span><span class="en">How It Works</span></a>
        <a href="#creator"><span class="ar">المصمّم والمطوّر</span><span class="en">Creator</span></a>
        <a href="#download"><span class="ar">التحميل</span><span class="en">Download</span></a>
      </nav>
      <div class="nav-actions">
        <button class="lang-switch" id="langToggle" type="button">English</button>
        <a class="top-dl" href="{dl_href}">
          <span class="ar">تحميل APK</span>
          <span class="en">Get APK</span>
        </a>
      </div>
    </div>
  </header>

  <main id="top">
    <section class="hero">
      <div class="wrap hero-grid">
        <div>
          <h1>
            <span class="ar">مدربك التلقائي المتكامل للشطرنج، من مستواك الحقيقي.</span>
            <span class="en">Your connected auto-coach, calibrated to your true level.</span>
          </h1>
          <p class="hero-lead">
            <span class="ar">اربط حسابك على Chess.com أو Lichess أو خُض اختبار المستوى والأسلوب (8 مواقف شاملة): يقرأ التطبيق تقييمك وآخر 50 مباراة تلقائياً، يحدّد مزاياك وعيوبك، ويبني لك سلسلة تدريب يومية متكاملة مع محرك Stockfish 19 Full NNUE و{openings_fmt} وضعية افتتاح و{puzzles_fmt} لغزاً — كل ذلك يعمل أوفلاين بالكامل.</span>
            <span class="en">Link Chess.com/Lichess or take the 8-position level &amp; style diagnostic test: ChessMind reads your last 50 games, diagnoses your strengths and weaknesses, and builds an automated 4-step daily plan backed 100% offline by Stockfish 19 Full NNUE, {openings_fmt} opening positions, and {puzzles_fmt} puzzles.</span>
          </p>

          <div class="cta-group">
            <a class="btn-download" href="{dl_href}"{dl_btn_style}>
              {dl_icon_svg}
              <span class="ar">{dl_label_ar}</span>
              <span class="en">{dl_label_en}</span>
            </a>{lite_cta_html}
            <a class="btn-secondary" href="#system">
              <span class="ar">تفاصيل المعمارية</span>
              <span class="en">Read Specifications</span>
            </a>
          </div>

          <div class="hero-meta">
            <span>
              <i class="status-dot"></i>
              <span class="ar">الإصدار v{version} · أندرويد للهاتف والتابلت</span>
              <span class="en">Release v{version} · Android Phone &amp; Tablet</span>
            </span>
            <span>
              <span class="ar">{puzzles_fmt} لغز أوفلاين بالكامل</span>
              <span class="en">{puzzles_fmt} offline puzzles</span>
            </span>
            <span>
              <span class="ar">162 درساً · 64 نهاية</span>
              <span class="en">162 lessons · 64 endgames</span>
            </span>
            <span>
              <span class="ar">{openings_fmt} وضعية افتتاح</span>
              <span class="en">{openings_fmt} opening positions</span>
            </span>
          </div>
        </div>

        <div class="hero-plate">
          <img
            class="hero-photo"
            src="/static/hero_chess.jpg"
            alt="رقعة شطرنج خشبية مع مسار حركة الحصان"
            width="1280"
            height="720"
            loading="eager"
          />
          <div class="coach-workbench">
            <div class="workbench-bar">
              <div class="move-tabs" role="tablist" aria-label="Coach examples">
                <button class="move-tab active" data-idx="0" type="button">14. Nxe5!!</button>
                <button class="move-tab" data-idx="1" type="button">19... Qe7??</button>
                <button class="move-tab" data-idx="2" type="button">4. Nf3</button>
              </div>
              <span style="font-size:12px;color:var(--muted);">
                <span class="ar">نموذج من الشرح العربي داخل التطبيق</span>
                <span class="en">Live coach explanation sample</span>
              </span>
            </div>
            <div class="workbench-note" id="coachSample"></div>
          </div>
        </div>
      </div>
    </section>

    <section class="ledger-section" id="system">
      <div class="wrap">
        <div class="ledger-intro">
          <h2>
            <span class="ar">سلسلة تدريب تلقائية مترابطة، أو وضع يدوي متى شئت.</span>
            <span class="en">One connected auto-coach chain, with manual freedom anytime.</span>
          </h2>
          <p>
            <span class="ar">لا تبحث عن ماذا تتدرب اليوم: يشخّص التطبيق مستواك وأخطاءك ويقرّر لك خطواتك الأربع بالترتيب، مع إمكانية التبديل للوضع اليدوي من الإعدادات بضغطة واحدة.</span>
            <span class="en">Stop guessing what to study: ChessMind diagnoses your games, pinpoints strengths and leaks, and guides you through a linked 4-step daily plan (or switch to Manual Mode in Settings anytime).</span>
          </p>
        </div>

        <div class="ledger">
          <div class="ledger-row">
            <h3><span class="ar">مزامنة تلقائية + تقرير المدرب بعد كل 3 مباريات</span><span class="en">Auto Sync, Deep Scan &amp; Coach Report</span></h3>
            <p><span class="ar">يجلب أول 50 مباراة لمعايرة مستواك، ثم آخر 10 مباريات تلقائياً عند كل فتح. ومع تراكم 3 مباريات جديدة يحللها بـ Stockfish 19 ويرسل لك إشعاراً يفتح تقرير «مزاياك وعيوبك» وأهم اللحظات الحاسمة فوراً.</span><span class="en">Pulls your first 50 games for instant placement, then auto-syncs latest 10 games on launch. Every 3 new games trigger background Stockfish 19 analysis and open your Strengths/Weaknesses Coach Report.</span></p>
            <div class="ledger-spec"><span class="ar">50 ← 10 ← إشعار كل 3 مباريات</span><span class="en">50 · 10 · Auto 3-Game Alert</span></div>
          </div>

          <div class="ledger-row">
            <h3><span class="ar">سلم 14 مرحلة + اختبار مستوى وأسلوب شامل</span><span class="en">14-Stage Ladder + Diagnostic Assessment</span></h3>
            <p><span class="ar">162 درساً بالتعليق الصوتي + 64 تدريباً للنهايات (مع الصمود لـ 25 نقلة). وإذا لم تربط حساباً، يحدّد الاختبار المتكامل (خبرتك وأسلوبك + 8 مواقف شاملة) مرحلتك ونقاط ضعفك ويدخلك مباشرة لخطتك.</span><span class="en">162 voice-narrated lessons + 64 endgame drills (including 25-move draw survival). No online handle? Our multi-domain diagnostic test calibrates your Elo, style, and starting plan immediately.</span></p>
            <div class="ledger-spec"><span class="ar">162 درساً · 64 نهاية</span><span class="en">162 lessons · 64 endgames</span></div>
          </div>

          <div class="ledger-row">
            <h3><span class="ar">مراجعة المباريات مع «أظهر السبب» و«الخطأ التالي»</span><span class="en">Game Review with “Show Why” &amp; Key Moments</span></h3>
            <p><span class="ar">دقة كل مرحلة (الافتتاحية / وسط اللعب / النهاية)، تنبيه فوري عند الخروج عن «نظريتك»، وقفز مباشر للأخطاء الحاسمة مع تفنيد تفاعلي نقلة بنقلة — وبضغطة تظهر خطوط Stockfish ومختبر FEN.</span><span class="en">Phase-by-phase accuracy, instant “Your Theory” opening deviation alerts, 1-tap Next Mistake jumps, and step-by-step interactive Show Why refutations on the board.</span></p>
            <div class="ledger-spec"><span class="ar">تفنيد تفاعلي · أوفلاين</span><span class="en">Interactive Show Why</span></div>
          </div>

          <div class="ledger-row">
            <h3><span class="ar">Stockfish 19 Big NNUE + نواة أوفلاين 100%</span><span class="en">100% Offline Stockfish 19 Full NNUE Core</span></h3>
            <p><span class="ar">محرك Stockfish 19 بالشبكة العصبية الكاملة (+3600 Elo) ونواة Rust السريعة مع {openings_fmt} وضعية افتتاح ببحث O(log N) من القرص و{puzzles_fmt} لغزاً في SQLite — يعمل بالكامل أوفلاين بلا اشتراك أو سيرفر.</span><span class="en">Multi-core Stockfish 19 Full Big NNUE (~3600+ Elo), native Rust Zobrist cache, {openings_fmt} binary opening positions in &lt;0.2ms, and {puzzles_fmt} indexed SQLite puzzles — 100% offline with zero servers required.</span></p>
            <div class="ledger-spec">Stockfish 19 NNUE + Rust</div>
          </div>
        </div>
      </div>
    </section>

    <section class="creator-section" id="creator">
      <div class="wrap creator-grid">
        <figure class="portrait-frame">
          <img
            src="/static/fares_mohamed.jpg?v=3"
            alt="المهندس فارس محمد، مصمم ومطور تطبيق ChessMind"
            width="1080"
            height="864"
            loading="lazy"
          />
        </figure>

        <div class="creator-copy">
          <h2>
            <span class="ar">م. فارس محمد</span>
            <span class="en">Eng. Fares Mohamed</span>
          </h2>
          <div class="creator-sub">
            <span class="ar">مصمّم ومطوّر ChessMind · مهندس برمجيات</span>
            <span class="en">Designer &amp; Creator of ChessMind · Software Engineer</span>
          </div>
          <p>
            <span class="ar">بُني <strong>ChessMind</strong> عن قناعة بأن تطبيقات الشطرنج يجب أن تمنح اللاعب صفاء الذهن لا زحام الأزرار. صُمّمت كل تفصيلة (من استجابة القطع على الرقعة وأصوات الخشب الطبيعي إلى نواة Rust والمزامنة الصامتة) لتعمل بانسيابية واحدة على الهاتف والتابلت.</span>
            <span class="en"><strong>ChessMind</strong> was built on a simple conviction: chess software should bring clarity of mind, not interface clutter. Every layer, from tactile board physics and studio wood audio to the native Rust core and silent sync, was crafted to feel effortless on both phone and tablet.</span>
          </p>
          <div class="colophon">
            Flutter &amp; Dart &nbsp;·&nbsp; Rust Native FFI &nbsp;·&nbsp; Stockfish NNUE &nbsp;·&nbsp; FastAPI &amp; Qwen AI
          </div>
        </div>
      </div>
    </section>

    <section class="download-close" id="download">
      <div class="wrap download-inner">
        <div>
          <h2>
            <span class="ar">حمّل ChessMind لهاتفك أو التابلت.</span>
            <span class="en">Install ChessMind on your phone or tablet.</span>
          </h2>
          <p class="download-notes">
            <span class="ar">الإصدار <strong>v{version}</strong>{(' · ' + updated_at) if updated_at else ''}: {notes_ar}</span>
            <span class="en">Version <strong>v{version}</strong>{(' · ' + updated_at) if updated_at else ''}: {notes_en}</span>
          </p>
          <div class="cta-group">
            <a class="btn-download" href="{dl_href}"{dl_btn_style}>
              {dl_icon_svg}
              <span class="ar">{dl_label_ar}</span>
              <span class="en">{dl_label_en}</span>
            </a>{lite_cta_html}
          </div>
        </div>

        <ol class="install-steps">
          <li>
            <strong><span class="ar">1. اختر النسخة المناسبة لجهازك</span><span class="en">1. Choose Full or Lite Edition</span></strong>
            <span><span class="ar">النسخة الكاملة (Full · arm64-v8a) تضم Stockfish 19 Big NNUE بالكامل، والنسخة الخفيفة (Lite · ARM64 + ARMv7a) أصغر حجماً للأجهزة الضعيفة مع تنزيل NNUE عند الطلب.</span><span class="en">Full Edition (arm64-v8a) bundles Stockfish 19 Big NNUE out of the box; Lite Edition (ARM64 + ARMv7a) stays compact for older devices with optional NNUE download.</span></span>
          </li>
          <li>
            <strong><span class="ar">2. تشخيص تلقائي لمرة واحدة</span><span class="en">2. Instant Auto-Diagnosis</span></strong>
            <span><span class="ar">اربط Chess.com أو Lichess أو خُض اختبار المستوى والأسلوب لتجهيز سلسلتك اليومية فوراً.</span><span class="en">Link Chess.com/Lichess or run the diagnostic test to auto-build your daily plan.</span></span>
          </li>
          <li>
            <strong><span class="ar">3. تدريب متكامل 100% أوفلاين</span><span class="en">3. 100% Offline Auto-Coach</span></strong>
            <span><span class="ar">جميع الـ {puzzles_fmt} لغز والـ {openings_fmt} افتتاح و162 درساً وStockfish 19 NNUE تعمل بلا إنترنت.</span><span class="en">All {puzzles_fmt} puzzles, {openings_fmt} openings, 162 lessons &amp; Stockfish 19 NNUE run fully offline.</span></span>
          </li>
        </ol>
      </div>
    </section>
  </main>

  <footer class="footer">
    <div class="wrap footer-inner">
      <div class="footer-author">
        <img class="footer-avatar" src="/static/fares_mohamed.jpg?v=3" alt="م. فارس محمد" width="68" height="68" loading="lazy" />
        <span>
          <span class="ar">تصميم وتطوير م. فارس محمد (Fares Mohamed)</span>
          <span class="en">Designed &amp; engineered by Eng. Fares Mohamed</span>
        </span>
      </div>
      <div>chess.digitbox.tech · v{version}</div>
    </div>
  </footer>

<script>
(() => {{
  const htmlEl = document.documentElement;
  const langBtn = document.getElementById('langToggle');
  const sampleBox = document.getElementById('coachSample');
  let lang = 'ar';
  let activeIdx = 0;

  const samples = [
    {{
      cls: 'good',
      verdictAr: 'نقلة عبقرية (!!)',
      verdictEn: 'Brilliant Move (!!)',
      ar: 'إزالة بيدق الوسط تفتح عمود الملك مباشرة وتضع الخصم بين خسارة الرخ أو تلقّي كش مات على الصف الخلفي.',
      en: 'Capturing the central pawn rips open the e-file, forcing Black to concede the rook or face back-rank mate.'
    }},
    {{
      cls: 'warn',
      verdictAr: 'خطأ فادح (??)',
      verdictEn: 'Blunder (??)',
      ar: 'انتبه! هذه النقلة تترك الحصان على c6 ومربع f7 تحت هجوم مزدوج. النقلة الهادئة Bd7 كانت تحمي الموقف بالكامل.',
      en: 'Careful: this leaves both f7 and the c6 knight exposed to a double attack. Playing Bd7 kept everything defended.'
    }},
    {{
      cls: 'calm',
      verdictAr: 'انتشار سليم (★)',
      verdictEn: 'Best Development (★)',
      ar: 'إخراج الحصان مبكراً نحو مربعات الوسط ينشّط قطعك ويجهّز الملك للتبييت الآمن قبل بدء الهجوم.',
      en: 'Developing the knight toward the center activates your pieces early and prepares safe kingside castling.'
    }}
  ];

  function renderSample() {{
    const s = samples[activeIdx];
    const title = lang === 'ar' ? s.verdictAr : s.verdictEn;
    const body = lang === 'ar' ? s.ar : s.en;
    sampleBox.innerHTML =
      '<span class="workbench-verdict ' + s.cls + '">' + title + '</span><br/>' + body;
  }}

  document.querySelectorAll('.move-tab').forEach(btn => {{
    btn.addEventListener('click', () => {{
      document.querySelectorAll('.move-tab').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      activeIdx = Number(btn.dataset.idx || 0);
      renderSample();
    }});
  }});

  langBtn.addEventListener('click', () => {{
    lang = lang === 'ar' ? 'en' : 'ar';
    htmlEl.lang = lang;
    htmlEl.dir = lang === 'ar' ? 'rtl' : 'ltr';
    langBtn.textContent = lang === 'ar' ? 'English' : 'العربية';
    renderSample();
  }});

  renderSample();
}})();
</script>
</body>
</html>"""
