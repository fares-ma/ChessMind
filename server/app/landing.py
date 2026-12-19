"""Royal Slate & Emerald bilingual (AR/EN) product page for ChessMind (chess.digitbox.tech)."""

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
    filename = str(raw.get("filename") or default_filename).strip() or default_filename
    abi = str(raw.get("abi") or default_abi).strip() or default_abi
    raw_dl = str(raw.get("download_path") or default_download_path).strip()
    if (raw_dl.startswith("/") and not raw_dl.startswith("//")) or raw_dl.startswith("https://"):
        download_path = raw_dl
    else:
        download_path = default_download_path
    has_external = download_path.startswith("https://")
    if has_external:
        raw_bytes = raw.get("size_bytes")
        size_bytes = int(raw_bytes) if isinstance(raw_bytes, (int, float)) and raw_bytes > 0 else 0
        raw_mb = str(raw.get("size_mb") or "").strip()
        if raw_mb:
            size_mb = raw_mb
        elif size_bytes > 0:
            size_mb = f"{size_bytes / (1024 * 1024):.1f}"
        else:
            size_mb = ""
    elif has_file:
        size_bytes = os.path.getsize(path)
        size_mb = f"{size_bytes / (1024 * 1024):.1f}" if size_bytes > 0 else ""
    else:
        size_bytes = 0
        size_mb = ""
    summary_ar = str(raw.get("summary_ar") or default_summary_ar).strip() or default_summary_ar
    summary_en = str(raw.get("summary_en") or default_summary_en).strip() or default_summary_en
    return {
        "available": has_file or has_external,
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
    apk_arm32_path: str = "",
) -> dict[str, Any]:
    """Reads release metadata dynamically so GitHub Releases or disk APKs update the site."""
    meta: dict[str, Any] = {
        "version": "9.2.1",
        "version_code": 21,
        "updated_at": "",
        "filename": "ChessMind-v9.2.1-arm64.apk",
        "notes_ar": "نسخة ChessMind v9.2.1 المتكاملة: واجهة Royal Slate & Emerald المينيماليست، جميع الأصول مدمجة بالكامل أوفلاين (Stockfish 19 Big NNUE + حزم الصوت العربية والإنجليزية + 3,864 افتتاحاً + 268 نهاية)، والسيرفر اختياري للأونلاين فقط.",
        "notes_en": "ChessMind v9.2.1 Full Offline Edition: Minimalist Royal Slate & Emerald UI with Stockfish 19 Full Big NNUE, AR/EN offline voice packs, 3,864 openings & 268 endgames all bundled in the APK—zero server dependency.",
    }
    raw_editions: dict[str, Any] = {}
    def _read_json(p: str) -> dict[str, Any] | None:
        if not p or not os.path.isfile(p):
            return None
        try:
            with open(p, "r", encoding="utf-8") as fh:
                parsed = json.load(fh)
            return parsed if isinstance(parsed, dict) else None
        except Exception:
            return None

    def _ver_key(d: dict[str, Any]) -> tuple[int, tuple[int, ...]]:
        vc = d.get("version_code")
        code = vc if isinstance(vc, int) and vc > 0 else 0
        parts: list[int] = []
        for tok in str(d.get("version") or "").split("."):
            try:
                parts.append(int(tok))
            except ValueError:
                parts.append(0)
        return (code, tuple(parts))

    bundled_meta = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "release_meta.json"))
    disk_raw = _read_json(meta_path)
    is_default_docker_meta = (meta_path or "").strip().replace("\\", "/") == "/data/release_meta.json"
    bundled_raw = (
        _read_json(bundled_meta)
        if (disk_raw is None or is_default_docker_meta) and os.path.abspath(meta_path or "") != bundled_meta
        else None
    )
    raw: dict[str, Any] | None = None
    if disk_raw and bundled_raw:
        b_ver = _ver_key(bundled_raw)
        d_ver = _ver_key(disk_raw)
        if b_ver > d_ver:
            raw = bundled_raw
        elif b_ver == d_ver and isinstance(bundled_raw.get("editions"), dict):
            merged_editions = dict(bundled_raw["editions"])
            if isinstance(disk_raw.get("editions"), dict):
                merged_editions.update(disk_raw["editions"])
            raw = {**disk_raw, "editions": merged_editions}
        else:
            raw = disk_raw
    else:
        raw = disk_raw or bundled_raw

    if raw is not None:
        for key in ("version", "updated_at", "filename", "notes_ar", "notes_en", "download_url"):
            val = raw.get(key)
            if isinstance(val, str) and val.strip():
                meta[key] = val.strip()
        vc = raw.get("version_code")
        if isinstance(vc, int) and vc > 0:
            meta["version_code"] = vc
        if isinstance(raw.get("editions"), dict):
            raw_editions = raw["editions"]

    resolved_full = apk_full_path.strip() or apk_path
    full_override = raw_editions.get("full") if isinstance(raw_editions.get("full"), dict) else {}
    if not full_override.get("download_path") and isinstance(meta.get("download_url"), str):
        full_override = {**full_override, "download_path": meta["download_url"]}
    full_info = _probe_edition_file(
        resolved_full,
        default_filename=meta["filename"],
        default_abi="arm64-v8a",
        default_download_path="/download/chessmind-full.apk",
        default_summary_ar="Stockfish 19 Full Big NNUE (~3600 إيلو) وحزم الصوت العربية والإنجليزية مدمجة 100% أوفلاين",
        default_summary_en="Stockfish 19 Full Big NNUE (~3600 Elo) & complete AR/EN offline voice packs + databases",
        raw_override=full_override,
    )

    editions_out: dict[str, Any] = {"full": full_info}
    arm32_raw = raw_editions.get("arm32")
    if isinstance(arm32_raw, dict):
        ver = meta["version"]
        arm32_info = _probe_edition_file(
            apk_arm32_path.strip(),
            default_filename=f"ChessMind-v{ver}-arm32.apk",
            default_abi="armeabi-v7a",
            default_download_path=f"https://github.com/fares-ma/ChessMind/releases/download/v{ver}/ChessMind-v{ver}-arm32.apk",
            default_summary_ar="نسخة 32-bit للأجهزة والتابلت (armeabi-v7a) مع Stockfish 19 Big NNUE وحزم الصوت أوفلاين بالكامل",
            default_summary_en="32-bit armeabi-v7a edition for tablets & 32-bit devices with Stockfish 19 Big NNUE & AR/EN voice packs",
            raw_override=arm32_raw,
        )
        editions_out["arm32"] = arm32_info

    has_apk = full_info["available"] or (bool(apk_path) and os.path.isfile(apk_path))
    meta["has_apk"] = has_apk
    meta["size_mb"] = full_info["size_mb"]
    meta["editions"] = editions_out
    return meta


def render_landing_html(
    *,
    puzzles_count: int,
    openings_count: int,
    release: dict[str, Any],
) -> str:
    raw_version = str(release.get("version", "9.2.1"))
    version = html.escape(raw_version)
    size_mb = html.escape(str(release.get("size_mb", "")))
    updated_at = html.escape(str(release.get("updated_at", "")))
    notes_ar = html.escape(str(release.get("notes_ar", "")))
    notes_en = html.escape(str(release.get("notes_en", "")))
    has_apk = bool(release.get("has_apk", False))

    puzzles_fmt = f"{max(puzzles_count, 181309):,}"
    openings_fmt = f"{max(openings_count, 983404):,}"

    editions = release.get("editions") if isinstance(release.get("editions"), dict) else {}
    full_ed = editions.get("full") if isinstance(editions.get("full"), dict) else {}
    full_size_bytes = int(full_ed.get("size_bytes") or 0)
    full_summary_ar = html.escape(str(full_ed.get("summary_ar") or "Stockfish 19 Full Big NNUE (~3600 إيلو) وحزم الصوت العربية والإنجليزية مدمجة أوفلاين"))
    full_summary_en = html.escape(str(full_ed.get("summary_en") or "Offline Stockfish 19 Full Big NNUE (~3600 Elo) & AR/EN voice packs bundled"))
    raw_full_dl = str(full_ed.get("download_path") or "").strip()
    arm32_ed = editions.get("arm32") if isinstance(editions.get("arm32"), dict) else {}
    arm32_dl_raw = str(arm32_ed.get("download_path") or "").strip()
    arm32_size_mb = html.escape(str(arm32_ed.get("size_mb") or "").strip())
    arm32_href = (
        html.escape(arm32_dl_raw)
        if (arm32_dl_raw.startswith("https://") or arm32_dl_raw.startswith("/download/"))
        else ""
    )
    arm32_label_ar = (
        f"نسخة التابلت 32-bit (armeabi-v7a · {arm32_size_mb} MB)"
        if arm32_size_mb
        else "نسخة التابلت 32-bit (armeabi-v7a)"
    )
    arm32_label_en = (
        f"32-bit Tablet APK (armeabi-v7a · {arm32_size_mb} MB)"
        if arm32_size_mb
        else "32-bit Tablet APK (armeabi-v7a)"
    )
    release_tag_url = html.escape(f"https://github.com/fares-ma/ChessMind/releases/tag/v{raw_version}")

    dl_label_ar = (
        f"تحميل التطبيق · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"تحميل التطبيق · v{version}"
    )
    dl_label_en = (
        f"Download App · v{version} ({size_mb} MB)"
        if has_apk and size_mb
        else f"Download App · v{version}"
    )
    if raw_full_dl.startswith("https://"):
        dl_href = html.escape(raw_full_dl)
    elif has_apk and full_size_bytes > 0:
        dl_href = f"/download/chessmind-latest.apk?b={full_size_bytes}"
    elif has_apk:
        dl_href = "/download/chessmind-latest.apk"
    else:
        dl_href = "#download"
    dl_btn_style = "" if has_apk else ' style="opacity:0.65;" aria-disabled="true"'

    json_ld = (
        json.dumps(
            {
                "@context": "https://schema.org",
                "@type": "SoftwareApplication",
                "name": "ChessMind",
                "operatingSystem": "Android",
                "applicationCategory": "GameApplication",
                "softwareVersion": raw_version,
                "url": "https://chess.digitbox.tech/",
                "downloadUrl": raw_full_dl if raw_full_dl.startswith("https://") else "https://chess.digitbox.tech/download/chessmind-latest.apk",
                "author": {"@type": "Person", "name": "Fares Mohamed"},
                "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
            },
            ensure_ascii=False,
        )
        .replace("<", "\\u003c")
        .replace(">", "\\u003e")
        .replace("&", "\\u0026")
    )

    knight_svg = (
        '<svg width="22" height="22" viewBox="0 0 256 256" fill="none" aria-hidden="true">'
        '<path d="M113,34 L99.5,52 L103,71 L113,62.5 Z M143,34 L156.5,52 L153,71 L143,62.5 Z '
        'M98,84 L116,102 L121.5,148 L115,148 L115,141 L98,110 Z '
        'M158,84 L140,102 L134.5,148 L141,148 L141,141 L158,110 Z '
        'M115,155 L141,155 L136,166.5 L120,166.5 Z '
        'M103.5,129 L85,179 L100,194 L84,206.5 L84,211 L172,211 L172,206.5 L156,194 '
        'L171,179 L152.5,129 L146.5,141 L146.5,159 L133.5,172 L131.5,198 L124.5,198 '
        'L122.5,172 L109.5,159 L109.5,141 Z" fill="currentColor"/>'
        '<path d="M128,29 Q129.5,74.5 146.5,78 Q129.5,81.5 128,127 Q126.5,81.5 109.5,78 Q126.5,74.5 128,29 Z" fill="#10B981"/>'
        '<path d="M82,217.5 L174,217.5 L178,226.5 L78,226.5 Z" fill="#10B981"/>'
        "</svg>"
    )

    dl_icon_svg = (
        '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
        'stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/>'
        "</svg>"
    )

    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="theme-color" content="#0D1117" />
<meta name="author" content="Fares Mohamed — فارس محمد" />
<meta name="description" content="ChessMind — تطبيق تدريب الشطرنج الهادئ للهاتف والتابلت. معايرة ومزامنة مع Chess.com وLichess، {puzzles_fmt} لغز أوفلاين، وStockfish 19 NNUE + Rust. تصميم وتطوير م. فارس محمد." />
<link rel="canonical" href="https://chess.digitbox.tech/" />
<meta property="og:title" content="ChessMind — عقل الشطرنج | م. فارس محمد" />
<meta property="og:description" content="تدرّب من مستواك الحقيقي، بلا زحام. 178 درساً، 268 نهاية، {puzzles_fmt} لغزاً أوفلاين، {openings_fmt} وضعية افتتاح، ومحرك Stockfish 19 NNUE." />
<meta property="og:image" content="https://chess.digitbox.tech/static/hero_chess.jpg" />
<meta property="og:type" content="website" />
<script type="application/ld+json">{json_ld}</script>
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 256 256'%3E%3Crect width='256' height='256' rx='60' fill='%230D1117'/%3E%3Cpath d='M113,34L99.5,52L103,71L113,62.5ZM143,34L156.5,52L153,71L143,62.5ZM98,84L116,102L121.5,148L115,148L115,141L98,110ZM158,84L140,102L134.5,148L141,148L141,141L158,110ZM115,155L141,155L136,166.5L120,166.5ZM103.5,129L85,179L100,194L84,206.5L84,211L172,211L172,206.5L156,194L171,179L152.5,129L146.5,141L146.5,159L133.5,172L131.5,198L124.5,198L122.5,172L109.5,159L109.5,141Z' fill='%23F7F6F3'/%3E%3Cpath d='M128,29Q129.5,74.5 146.5,78Q129.5,81.5 128,127Q126.5,81.5 109.5,78Q126.5,74.5 128,29Z' fill='%2310B981'/%3E%3Cpath d='M82,217.5L174,217.5L178,226.5L78,226.5Z' fill='%2310B981'/%3E%3C/svg%3E" />
<title>ChessMind — عقل الشطرنج | م. فارس محمد</title>
<link rel="preconnect" href="https://fonts.googleapis.com" />
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
<link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800&family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet" />
<style>
  :root {{
    color-scheme: dark;
    --bg: #0D1117;
    --surface: #131922;
    --surface-2: #1A222E;
    --line: rgba(255, 255, 255, 0.08);
    --line-strong: rgba(255, 255, 255, 0.16);
    --ink: #F7F6F3;
    --body: #C9D1D9;
    --muted: #8B949E;
    --on-emerald: #071A12;
    --emerald: #10B981;
    --emerald-deep: #0F8A65;
    --amber: #F59E0B;
    --coral: #F87171;
  }}

  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html {{
    scroll-behavior: smooth;
    background: var(--bg);
    scrollbar-color: #263040 #0D1117;
    scrollbar-width: thin;
  }}
  @media (prefers-reduced-motion: reduce) {{
    html {{ scroll-behavior: auto; }}
    *, *::before, *::after {{ transition: none !important; animation: none !important; }}
  }}
  ::-webkit-scrollbar {{ width: 8px; height: 8px; }}
  ::-webkit-scrollbar-track {{ background: var(--bg); }}
  ::-webkit-scrollbar-thumb {{ background: #263040; border-radius: 99px; }}
  ::selection {{ background: var(--emerald); color: var(--on-emerald); }}

  body {{
    font-family: "Cairo", "Inter", sans-serif;
    background:
      radial-gradient(960px 500px at 50% -140px, rgba(16, 185, 129, 0.11), transparent 65%),
      var(--bg);
    color: var(--body);
    font-size: 16px;
    line-height: 1.72;
    -webkit-font-smoothing: antialiased;
    text-rendering: optimizeLegibility;
    overflow-x: hidden;
  }}
  html[lang="en"] body {{ font-family: "Inter", "Cairo", sans-serif; }}
  html[lang="en"] h1,
  html[lang="en"] h2,
  html[lang="en"] .brand-title {{
    font-family: "Inter", "Cairo", sans-serif;
  }}

  a {{ color: inherit; text-decoration: none; }}
  button {{ font: inherit; color: inherit; background: none; border: 0; cursor: pointer; }}
  :focus-visible {{ outline: 2px solid var(--emerald); outline-offset: 3px; border-radius: 8px; }}

  .wrap {{
    width: 100%;
    max-width: 1120px;
    margin: 0 auto;
    padding: 0 24px;
  }}

  /* Sticky Minimal Top Navigation */
  .topbar {{
    position: sticky;
    top: 0;
    z-index: 30;
    background: rgba(13, 17, 23, 0.90);
    border-bottom: 1px solid var(--line);
  }}
  .topbar-inner {{
    height: 64px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 18px;
  }}
  .brand {{
    display: inline-flex;
    align-items: center;
    gap: 10px;
    color: var(--ink);
  }}
  .brand-mark {{
    width: 36px;
    height: 36px;
    border-radius: 10px;
    background: var(--surface);
    color: var(--ink);
    border: 1px solid var(--line-strong);
    display: grid;
    place-items: center;
    flex-shrink: 0;
  }}
  .brand-title {{
    font-weight: 800;
    font-size: 16.5px;
    letter-spacing: -0.02em;
    white-space: nowrap;
  }}
  .nav-links {{
    display: flex;
    align-items: center;
    gap: 26px;
    font-size: 14px;
    color: var(--muted);
  }}
  .nav-links a {{ transition: color 0.16s ease; }}
  .nav-links a:hover {{ color: var(--ink); }}
  .nav-actions {{
    display: flex;
    align-items: center;
    gap: 9px;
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
    background: var(--emerald);
    color: var(--on-emerald);
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
    transition: background 0.16s ease;
  }}
  .top-dl:hover {{ background: #34D399; }}

  /* Hero */
  .hero {{
    padding: 68px 0 44px;
  }}
  .hero-grid {{
    display: grid;
    grid-template-columns: 1.02fr 0.98fr;
    gap: 48px;
    align-items: center;
  }}
  .hero-badge {{
    display: inline-flex;
    align-items: center;
    gap: 8px;
    padding: 6px 13px;
    border-radius: 999px;
    border: 1px solid var(--line);
    background: var(--surface);
    color: var(--body);
    font-size: 12.5px;
    font-weight: 500;
    margin-bottom: 18px;
  }}
  .status-dot {{
    width: 7px;
    height: 7px;
    border-radius: 99px;
    background: var(--emerald);
    display: inline-block;
  }}
  .hero h1 {{
    color: var(--ink);
    font-size: clamp(2.15rem, 4.2vw, 3.35rem);
    font-weight: 700;
    line-height: 1.16;
    letter-spacing: -0.03em;
    text-wrap: balance;
    max-width: 16ch;
    margin-bottom: 16px;
  }}
  .hero-lead {{
    font-size: 1.04rem;
    line-height: 1.75;
    color: var(--body);
    max-width: 50ch;
    margin-bottom: 26px;
  }}
  .cta-group {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 11px;
    margin-bottom: 18px;
  }}
  .btn-download {{
    display: inline-flex;
    align-items: center;
    gap: 9px;
    padding: 14px 26px;
    border-radius: 999px;
    background: var(--emerald);
    color: var(--on-emerald);
    font-size: 14.5px;
    font-weight: 800;
    box-shadow: 0 12px 30px rgba(16, 185, 129, 0.24);
    transition: transform 0.2s cubic-bezier(0.16, 1, 0.3, 1), background 0.16s ease;
  }}
  .btn-download:hover {{
    transform: translateY(-2px);
    background: #34D399;
  }}
  .btn-secondary {{
    display: inline-flex;
    align-items: center;
    gap: 8px;
    padding: 13px 20px;
    border-radius: 999px;
    border: 1px solid var(--line);
    color: var(--ink);
    font-size: 14px;
    font-weight: 500;
    transition: border-color 0.16s ease, background 0.16s ease;
  }}
  .btn-secondary:hover {{
    border-color: var(--line-strong);
    background: var(--surface);
  }}
  .hero-subnote {{
    font-size: 13px;
    color: var(--muted);
  }}

  /* Hero Visual Plate */
  .hero-plate {{
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: 20px;
    overflow: hidden;
    box-shadow: 0 24px 60px rgba(0, 0, 0, 0.56);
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
    padding: 18px 20px 20px;
    border-top: 1px solid var(--line);
  }}
  .workbench-bar {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    margin-bottom: 12px;
  }}
  .move-tabs {{
    display: flex;
    flex-wrap: wrap;
    gap: 7px;
  }}
  .move-tab {{
    padding: 5px 12px;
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
  .move-tab:hover {{ color: var(--ink); border-color: var(--line-strong); }}
  .move-tab.active {{ background: var(--emerald); color: var(--on-emerald); border-color: var(--emerald); }}
  .workbench-note {{
    font-size: 14px;
    line-height: 1.65;
    color: var(--body);
    min-height: 68px;
  }}
  .workbench-verdict {{ display: inline-block; font-weight: 700; margin-bottom: 4px; }}
  .workbench-verdict.good {{ color: var(--emerald); }}
  .workbench-verdict.warn {{ color: var(--coral); }}
  .workbench-verdict.calm {{ color: var(--amber); }}

  /* Stats Strip */
  .stats-band {{
    padding: 10px 0 64px;
  }}
  .stats-grid {{
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 14px;
  }}
  .stat-card {{
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: 16px;
    padding: 18px 20px;
  }}
  .stat-num {{
    color: var(--ink);
    font-size: 1.55rem;
    font-weight: 700;
    font-variant-numeric: tabular-nums;
    letter-spacing: -0.02em;
    margin-bottom: 3px;
  }}
  .stat-label {{
    color: var(--muted);
    font-size: 13px;
  }}

  /* Features Grid */
  .features-section {{
    padding: 72px 0;
    border-top: 1px solid var(--line);
  }}
  .section-head {{
    max-width: 58ch;
    margin-bottom: 36px;
  }}
  .section-head h2 {{
    color: var(--ink);
    font-size: clamp(1.65rem, 3vw, 2.3rem);
    font-weight: 700;
    line-height: 1.22;
    letter-spacing: -0.025em;
    margin-bottom: 10px;
  }}
  .section-head p {{
    color: var(--muted);
    font-size: 0.98rem;
  }}
  .feature-grid {{
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 16px;
  }}
  .feature-card {{
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: 18px;
    padding: 24px;
    transition: border-color 0.18s ease;
  }}
  .feature-card:hover {{
    border-color: var(--line-strong);
  }}
  .feature-tag {{
    display: inline-block;
    font-size: 12px;
    font-weight: 700;
    color: var(--emerald);
    margin-bottom: 10px;
  }}
  .feature-card h3 {{
    color: var(--ink);
    font-size: 1.1rem;
    font-weight: 600;
    margin-bottom: 8px;
  }}
  .feature-card p {{
    color: var(--body);
    font-size: 0.94rem;
    line-height: 1.7;
  }}

  /* Creator Section */
  .creator-section {{
    padding: 76px 0;
    border-top: 1px solid var(--line);
  }}
  .creator-grid {{
    display: grid;
    grid-template-columns: 1.04fr 0.96fr;
    gap: 48px;
    align-items: center;
  }}
  .portrait-frame {{
    border-radius: 18px;
    overflow: hidden;
    border: 1px solid rgba(255, 255, 255, 0.11);
    background: #08090C;
    box-shadow: 0 22px 54px rgba(0, 0, 0, 0.56);
  }}
  .portrait-frame img {{ width: 100%; height: auto; display: block; }}
  .creator-copy h2 {{
    color: var(--ink);
    font-size: clamp(1.75rem, 3vw, 2.4rem);
    font-weight: 700;
    line-height: 1.2;
    letter-spacing: -0.025em;
    margin-bottom: 6px;
  }}
  .creator-sub {{
    font-size: 14px;
    color: var(--emerald);
    font-weight: 600;
    margin-bottom: 16px;
  }}
  .creator-copy p {{
    font-size: 0.98rem;
    line-height: 1.78;
    color: var(--body);
    max-width: 54ch;
    margin-bottom: 18px;
  }}
  .colophon {{
    padding-top: 14px;
    border-top: 1px solid var(--line);
    font-size: 13px;
    color: var(--muted);
  }}

  /* Download Section */
  .download-close {{
    padding: 76px 0 84px;
    border-top: 1px solid var(--line);
    background: var(--surface);
  }}
  .download-inner {{
    display: grid;
    grid-template-columns: 1.05fr 0.95fr;
    gap: 40px;
    align-items: start;
  }}
  .download-inner h2 {{
    color: var(--ink);
    font-size: clamp(1.7rem, 3vw, 2.35rem);
    font-weight: 700;
    line-height: 1.2;
    letter-spacing: -0.025em;
    margin-bottom: 12px;
  }}
  .download-notes {{
    font-size: 0.96rem;
    color: var(--body);
    max-width: 54ch;
    margin-bottom: 22px;
    line-height: 1.72;
  }}
  .edition-cards {{
    display: grid;
    gap: 12px;
  }}
  .edition-box {{
    background: var(--bg);
    border: 1px solid var(--line);
    border-radius: 16px;
    padding: 18px 20px;
  }}
  .edition-box strong {{
    display: block;
    color: var(--ink);
    font-size: 15px;
    margin-bottom: 4px;
  }}
  .edition-box p {{
    color: var(--muted);
    font-size: 13.5px;
    line-height: 1.6;
  }}

  /* Footer */
  .footer {{
    border-top: 1px solid var(--line);
    padding: 26px 0 34px;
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
    gap: 10px;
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
    .hero {{ padding: 44px 0 32px; }}
    .hero-grid,
    .creator-grid,
    .download-inner {{
      grid-template-columns: 1fr;
      gap: 30px;
    }}
    .stats-grid,
    .feature-grid {{
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }}
  }}
  @media (max-width: 560px) {{
    .wrap {{ padding: 0 18px; }}
    .stats-grid,
    .feature-grid {{
      grid-template-columns: 1fr;
    }}
    .brand-mark {{ width: 32px; height: 32px; }}
    .brand-title {{ font-size: 15px; }}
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
        <a href="#features"><span class="ar">المميزات</span><span class="en">Features</span></a>
        <a href="#creator"><span class="ar">عن المطوّر</span><span class="en">Creator</span></a>
        <a href="#download"><span class="ar">التحميل</span><span class="en">Download</span></a>
      </nav>
      <div class="nav-actions">
        <button class="lang-switch" id="langToggle" type="button">English</button>
        <a class="top-dl" href="{dl_href}">
          <span class="ar">تحميل</span>
          <span class="en">Download</span>
        </a>
      </div>
    </div>
  </header>

  <main id="top">
    <section class="hero">
      <div class="wrap hero-grid">
        <div>
          <div class="hero-badge">
            <i class="status-dot"></i>
            <span class="ar">الإصدار v{version} · Android · iOS · Web</span>
            <span class="en">v{version} · Android · iOS · Web</span>
          </div>
          <h1>
            <span class="ar">تدرّب على الشطرنج بصفاء ذهن، أوفلاين بالكامل.</span>
            <span class="en">Calm, offline-first chess training at your true level.</span>
          </h1>
          <p class="hero-lead">
            <span class="ar">اربط حسابك على Chess.com أو Lichess (أو ابدأ باختبار المستوى السريع) ليقرأ التطبيق مستواك ويبني لك خطة تدريب يومية مع Stockfish 19 NNUE وتعليق صوتي بالعربية والإنجليزية — بلا اشتراكات وبلا إنترنت.</span>
            <span class="en">Connect Chess.com or Lichess—or take a quick 8-position test—for a personalized training path powered 100% offline by Stockfish 19 NNUE, Rust analytics, and voiced game reviews.</span>
          </p>

          <div class="cta-group">
            <a class="btn-download" href="{dl_href}"{dl_btn_style}>
              {dl_icon_svg}
              <span class="ar">{dl_label_ar}</span>
              <span class="en">{dl_label_en}</span>
            </a>
            <a class="btn-secondary" href="#features">
              <span class="ar">استكشف المميزات</span>
              <span class="en">Explore Features</span>
            </a>
          </div>
          <div class="hero-subnote">
            <span class="ar">يعمل 100% أوفلاين على الهاتف والتابلت · السيرفر اختياري للأونلاين فقط</span>
            <span class="en">100% offline on phone &amp; tablet · optional server only for online matches</span>
            {(f'<div style="margin-top:8px;"><a href="{arm32_href}" style="color:var(--emerald);font-weight:700;text-decoration:underline;text-underline-offset:4px;"><span class="ar">هل تستخدم تابلت أو جهازاً أقدم (32-bit)؟ حمّل {arm32_label_ar}</span><span class="en">Older tablet or 32-bit Android? Download {arm32_label_en}</span></a></div>' if arm32_href else '')}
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
                <span class="ar">معاينة شرح المدرب</span>
                <span class="en">Live Coach Preview</span>
              </span>
            </div>
            <div class="workbench-note" id="coachSample"></div>
          </div>
        </div>
      </div>
    </section>

    <section class="stats-band" aria-label="Key Numbers">
      <div class="wrap stats-grid">
        <div class="stat-card">
          <div class="stat-num">{puzzles_fmt}+</div>
          <div class="stat-label"><span class="ar">لغز تكتيكي أوفلاين</span><span class="en">Offline Tactical Puzzles</span></div>
        </div>
        <div class="stat-card">
          <div class="stat-num">{openings_fmt}+</div>
          <div class="stat-label"><span class="ar">وضعية افتتاحية فورية</span><span class="en">Instant Opening Positions</span></div>
        </div>
        <div class="stat-card">
          <div class="stat-num">178</div>
          <div class="stat-label"><span class="ar">درساً تفاعلياً بالتدرّج</span><span class="en">Structured Interactive Lessons</span></div>
        </div>
        <div class="stat-card">
          <div class="stat-num">268</div>
          <div class="stat-label"><span class="ar">تدريباً على النهايات</span><span class="en">Endgame Drills &amp; Endings</span></div>
        </div>
      </div>
    </section>

    <section class="features-section" id="features">
      <div class="wrap">
        <div class="section-head">
          <h2>
            <span class="ar">كل ما تحتاجه لتطوّر مستواك في مكان واحد هادئ.</span>
            <span class="en">Everything you need to improve, without interface clutter.</span>
          </h2>
          <p>
            <span class="ar">تصميم بسيط بـ 4 تبويبات واضحة يجمع التعلّم، الألغاز، اللعب، ومراجعة المباريات.</span>
            <span class="en">A clean 4-tab workspace uniting structured study, puzzles, play, and game review.</span>
          </p>
        </div>

        <div class="feature-grid">
          <article class="feature-card">
            <span class="feature-tag"><span class="ar">التحليل والصوت</span><span class="en">Coach &amp; Audio</span></span>
            <h3><span class="ar">مدرب تلقائي ومراجعة صوتية عربية</span><span class="en">Auto-Coach &amp; Voiced Game Review</span></h3>
            <p><span class="ar">يسحب آخر مبارياتك من Chess.com وLichess، يشرح أخطاءك بميزة «أظهر السبب»، ويقدّم التعليق الصوتي بالفصحى والعامية المصرية والإنجليزية أوفلاين.</span><span class="en">Syncs your Chess.com &amp; Lichess games, shows interactive refutations with Show Why, and narrates reviews offline in Arabic (MSA &amp; Egyptian) and English.</span></p>
          </article>

          <article class="feature-card">
            <span class="feature-tag"><span class="ar">المنهج والافتتاحيات</span><span class="en">Openings &amp; Endgames</span></span>
            <h3><span class="ar">سلم الدروس، 3,864 افتتاحاً و268 نهاية</span><span class="en">Pro Openings Picker, Endgames &amp; Bosses</span></h3>
            <p><span class="ar">منتقي افتتاحيات ذكي (3,864 خطاً) ومنتقي نهايات (+268 تدريباً) مع نظام إعادة التكرار عند الخطأ، 16 فصلاً تفاعلياً، ومعارك أبطال الشطرنج.</span><span class="en">3,864 opening lines and 268+ endgame drills with smart mastery re-queuing, 16 structured chapters, and Royal Defenders Boss Battles.</span></p>
          </article>

          <article class="feature-card">
            <span class="feature-tag"><span class="ar">الأداء الأوفلاين</span><span class="en">Offline Core</span></span>
            <h3><span class="ar">محرك Stockfish 19 Full + نواة Rust</span><span class="en">100% Offline Stockfish 19 Big NNUE + Rust</span></h3>
            <p><span class="ar">تحليل فائق السرعة بـ Stockfish 19 Full Big NNUE (~3600 إيلو) ونواة Rust أصلية مع قاعدة ألغاز وافتتاحيات وحزم صوت عربية وإنجليزية مدمجة بالكامل داخل التطبيق دون أي اعتماد على السيرفر.</span><span class="en">Multi-core Stockfish 19 Full Big NNUE (~3600 Elo) and native Rust bitboard core backed by local SQLite puzzles, opening books, and AR/EN voice packs 100% inside the APK—no server needed.</span></p>
          </article>

          <article class="feature-card">
            <span class="feature-tag"><span class="ar">الأونلاين الاختياري</span><span class="en">Optional Online</span></span>
            <h3><span class="ar">غرف خاصة، Chess960 والأصدقاء</span><span class="en">Online Rooms, Sync &amp; Friends</span></h3>
            <p><span class="ar">سيرفر خفيف ومستقل يُستخدم فقط للمباريات الأونلاين وغرف الأصدقاء والمزامنة السحابية الاختيارية — بينما يظل التدريب واللعب والتحليل أوفلاين بالكامل.</span><span class="en">Lightweight optional server strictly for online rooms, friend challenges, and cloud sync—while all training, puzzles, and Stockfish analysis work 100% offline.</span></p>
          </article>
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
            <span class="ar">بُني <strong>ChessMind</strong> ليمنح لاعب الشطرنج أداة تدريب واضحة وبلا تشويش. كل تفصيلة — من سلاسة الرقعة والصوتيات إلى نواة Rust ومحرك Stockfish — صُمّمت لتعمل بسرعة وثبات على الهاتف والتابلت.</span>
            <span class="en"><strong>ChessMind</strong> was crafted to give chess players clarity instead of visual noise. Every layer—from board feel and offline voice packs to the Rust core and Stockfish engine—is built to feel fast and effortless.</span>
          </p>
          <div class="colophon">
            Flutter &amp; Dart &nbsp;·&nbsp; Rust Native FFI &nbsp;·&nbsp; Stockfish 19 NNUE &nbsp;·&nbsp; FastAPI
          </div>
        </div>
      </div>
    </section>

    <section class="download-close" id="download">
      <div class="wrap download-inner">
        <div>
          <h2>
            <span class="ar">حمّل الإصدار v{version} الآن.</span>
            <span class="en">Get ChessMind v{version}.</span>
          </h2>
          <p class="download-notes">
            <span class="ar">{notes_ar}{(' · ' + updated_at) if updated_at else ''}</span>
            <span class="en">{notes_en}{(' · ' + updated_at) if updated_at else ''}</span>
          </p>
          <div class="cta-group">
            <a class="btn-download" href="{dl_href}"{dl_btn_style}>
              {dl_icon_svg}
              <span class="ar">{dl_label_ar}</span>
              <span class="en">{dl_label_en}</span>
            </a>
            {(f'<a class="btn-secondary" href="{arm32_href}">{dl_icon_svg}<span class="ar">{arm32_label_ar}</span><span class="en">{arm32_label_en}</span></a>' if arm32_href else '')}
          </div>
        </div>

        <div class="edition-cards">
          <div class="edition-box">
            <strong><span class="ar">النسخة المتكاملة أوفلاين (v{version} · arm64-v8a)</span><span class="en">Self-Contained Offline APK (v{version} · arm64-v8a)</span></strong>
            <p><span class="ar">{full_summary_ar} — كل المحركات والأصوات وقواعد البيانات مدمجة بالكامل داخل التطبيق دون الحاجة لأي تحميل إضافي من السيرفر.</span><span class="en">{full_summary_en} — complete engine weights, voice packs, and chess databases are bundled inside the APK with zero server downloads required.</span></p>
          </div>
          {(f'<div class="edition-box"><strong><span class="ar">نسخة الأجهزة والتابلت 32-bit (v{version} · armeabi-v7a)</span><span class="en">32-bit Tablet APK (v{version} · armeabi-v7a)</span></strong><p><span class="ar">مخصّصة للتابلت والهواتف بمعالج 32-bit (مثل Galaxy Tab A) مع نفس المحرك الكامل وحزم الصوت أوفلاين.</span><span class="en">Built for 32-bit Android tablets &amp; phones (such as Galaxy Tab A) with the same full offline engine and voice packs.</span></p></div>' if arm32_href else '')}
          <div class="edition-box">
            <strong><span class="ar">تنبيه متصفح Chrome عند التحميل المباشر</span><span class="en">Chrome Sideloading Guide</span></strong>
            <p><span class="ar">يعرض متصفح Chrome تحذير «قد يكون هذا الملف ضارًا» تلقائياً لأي ملف APK يتم تحميله من خارج متجر Play — اختر <strong>«التنزيل على أي حال»</strong> ثم فعّل <strong>«السماح من هذا المصدر»</strong> عند التثبيت. يمكنك أيضاً التحقق مباشرة من <a href="{release_tag_url}" style="color:var(--emerald);text-decoration:underline;">صفحة الإصدار الرسمية على GitHub</a>.</span><span class="en">Chrome displays a standard &ldquo;File might be harmful&rdquo; prompt for all APKs downloaded outside Google Play — tap <strong>Download anyway</strong> and allow <strong>Install unknown apps</strong> once. You can also inspect the signed build on the <a href="{release_tag_url}" style="color:var(--emerald);text-decoration:underline;">official GitHub Release page</a>.</span></p>
          </div>
          <div class="edition-box">
            <strong><span class="ar">دور السيرفر الأونلاين (اختياري)</span><span class="en">Optional Online Server</span></strong>
            <p><span class="ar">يخدم فقط غرف اللعب الأونلاين وتحديات الأصدقاء والمزامنة الاختيارية؛ ولا يحتاج التطبيق إليه للتدريب أو التحليل اليومي.</span><span class="en">Powers live online rooms, friend challenges, and optional cloud sync—never required for daily offline training or analysis.</span></p>
          </div>
        </div>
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
      <div><a href="/privacy" style="color:inherit;text-decoration:none;"><span class="ar">سياسة الخصوصية</span><span class="en">Privacy</span></a> · <a href="/delete-account" style="color:inherit;text-decoration:none;"><span class="ar">حذف الحساب</span><span class="en">Delete Account</span></a> · chess.digitbox.tech · v{version}</div>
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
