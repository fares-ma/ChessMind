#!/usr/bin/env python3
"""Build the voiced-game-review clip packs (assets/audio/review_voice/{en,ar}/).

This folder (`_build/`) is NOT bundled into the app: pubspec only lists the
`en/` and `ar/` sub-folders.

English (`en`) -- imported from Lotus Chess 4.0.6 (personal use, see
../README.md). Lotus ships `assets/review_voice/en/clips.bin` (29.7 MB) plus an
`index.json` that maps a phrase key to `[byteOffset, byteLength, samples]`:

* every slice of `clips.bin` is a complete MP3 file (ID3v2 tag + Xing "Info"
  frame with a LAME tag + MPEG-1 Layer III frames, CBR 48 kb/s, mono,
  44.1 kHz, encoded by Lavc61);
* `samples` is the gapless length in PCM samples:
  `frames * 1152 - encoderDelay - padding` (delay/padding from the LAME tag);
* keys: `p:<prose fragment>` (909) and `s:<slot>:<value>|mid|end` (2104):
  `s:move:<SAN>`, `s:square:<sq>`, `s:file:<f>` and `s:number:<n>`, recorded
  twice -- with mid-sentence (`mid`) or sentence-final (`end`) intonation.
  Lotus narrates a commentary line by concatenating the fragments.

We split the bin into one file per clip (`NNNN.mp3`) because a 30 MB blob
cannot be range-read from Flutter assets on Web (the whole file would be
downloaded/decoded on first use) and would be loaded fully into RAM on
Android; per-clip files are fetched lazily, cached by the browser and never
hold more than the current sentence in memory.

Arabic (`ar`) -- Lotus has no Arabic review pack, so we render ChessMind's own
vocabulary (lib/core/audio/review_voice/arabic_review_phrases.dart) offline
with the Windows OneCore Arabic voice (winrt_tts.ps1), trim the TTS silence,
loudness-normalise and encode in exactly the same MP3 format as the English
pack, so both packs share one player.

Output `index.json`:
  {"format": 1, "lang": "en", "source": "...", "rate": 44100,
   "clips": {"<key>": [fileId, samples, encoderDelay, padding], ...},
   "pause": [fileId, samples, encoderDelay, padding]}

Usage:
  python build_review_voice.py en <lotus index.json> <lotus clips.bin>
  python build_review_voice.py ar
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
VOICE_ROOT = REPO / 'assets' / 'audio' / 'review_voice'
AR_PHRASES_DART = REPO / 'lib' / 'core' / 'audio' / 'review_voice' / 'arabic_review_phrases.dart'
FRAME_SAMPLES = 1152
FFMPEG = os.environ.get('FFMPEG') or shutil.which('ffmpeg') or 'ffmpeg'


def _id3_size(data: bytes) -> int:
    if data[:3] != b'ID3':
        return 0
    s = data[6:10]
    return 10 + ((s[0] & 0x7F) << 21 | (s[1] & 0x7F) << 14 | (s[2] & 0x7F) << 7 | (s[3] & 0x7F))


def parse_mp3_gapless(data: bytes) -> tuple[int, int, int, int]:
    """Returns (frames, encoderDelay, padding, samples) from the Xing/LAME tag."""
    i = _id3_size(data)
    if data[i] != 0xFF or (data[i + 1] & 0xE0) != 0xE0:
        raise ValueError('no MPEG frame after ID3')
    for tag in (b'Info', b'Xing'):
        j = data.find(tag, i, i + 64)
        if j >= 0:
            break
    else:
        raise ValueError('no Xing/Info tag')
    flags = int.from_bytes(data[j + 4:j + 8], 'big')
    p = j + 8
    frames = 0
    if flags & 1:
        frames = int.from_bytes(data[p:p + 4], 'big')
        p += 4
    if flags & 2:
        p += 4
    if flags & 4:
        p += 100
    if flags & 8:
        p += 4
    lame = data[p:p + 24]
    d = lame[21:24]
    delay = (d[0] << 4) | (d[1] >> 4)
    padding = ((d[1] & 0x0F) << 8) | d[2]
    return frames, delay, padding, frames * FRAME_SAMPLES - delay - padding


def _write_index(out: Path, meta: dict, clips: dict, pause: list | None) -> None:
    payload = dict(meta)
    payload['clips'] = clips
    if pause is not None:
        payload['pause'] = pause
    (out / 'index.json').write_text(
        json.dumps(payload, ensure_ascii=False, separators=(',', ':'), sort_keys=False),
        encoding='utf-8',
    )


def _ffmpeg_encode(src_args: list[str], dst: Path, filters: str | None) -> None:
    cmd = [FFMPEG, '-hide_banner', '-loglevel', 'error', '-y', *src_args]
    if filters:
        cmd += ['-af', filters]
    cmd += ['-ac', '1', '-ar', '44100', '-c:a', 'libmp3lame', '-b:a', '48k',
            '-write_id3v1', '0', '-id3v2_version', '0', str(dst)]
    subprocess.run(cmd, check=True)


def _make_pause(out: Path, file_id: int, seconds: float = 0.16) -> list:
    dst = out / f'{file_id:04d}.mp3'
    _ffmpeg_encode(['-f', 'lavfi', '-t', str(seconds), '-i', 'anullsrc=r=44100:cl=mono'], dst, None)
    frames, delay, pad, samples = parse_mp3_gapless(dst.read_bytes())
    return [file_id, samples, delay, pad]


def build_en(index_path: Path, bin_path: Path) -> None:
    src = json.loads(index_path.read_text(encoding='utf-8'))
    blob = bin_path.read_bytes()
    out = VOICE_ROOT / 'en'
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    items = sorted(src['clips'].items(), key=lambda kv: kv[1][0])
    clips: dict[str, list] = {}
    mismatches = 0
    for n, (key, (off, length, samples)) in enumerate(items, start=1):
        data = blob[off:off + length]
        _, delay, pad, computed = parse_mp3_gapless(data)
        if computed != samples:
            mismatches += 1
        (out / f'{n:04d}.mp3').write_bytes(data)
        clips[key] = [n, samples, delay, pad]
    pause = _make_pause(out, len(items) + 1)
    _write_index(out, {
        'format': 1,
        'lang': 'en',
        'source': 'lotus_chess_4.0.6',
        'source_asset': 'assets/review_voice/en/clips.bin',
        'source_version': src.get('version'),
        'source_sha256': src.get('bin'),
        'rate': src.get('rate', 44100),
    }, clips, pause)
    print(f'en: {len(clips)} clips, gapless-length mismatches: {mismatches}')


def _parse_arabic_phrases() -> dict[str, str]:
    text = AR_PHRASES_DART.read_text(encoding='utf-8')
    start = text.index('kArabicReviewPhrases')
    end = text.index('};', start)
    return dict(re.findall(r"'([^']+)':\s*'([^']*)'", text[start:end]))


def build_ar() -> None:
    phrases = _parse_arabic_phrases()
    out = VOICE_ROOT / 'ar'
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    with tempfile.TemporaryDirectory() as tmp_s:
        tmp = Path(tmp_s)
        ids = {key: n for n, key in enumerate(phrases, start=1)}
        req = [{'key': f'{ids[k]:04d}', 'text': v} for k, v in phrases.items()]
        (tmp / 'in.json').write_text(json.dumps(req, ensure_ascii=False), encoding='utf-8')
        subprocess.run([
            'powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            str(HERE / 'winrt_tts.ps1'), '-JsonIn', str(tmp / 'in.json'), '-OutDir', str(tmp),
        ], check=True)
        trim = ('silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.03,'
                'areverse,silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.05,'
                'areverse,loudnorm=I=-17:TP=-2:LRA=11,aresample=44100')
        clips: dict[str, list] = {}
        for key, n in ids.items():
            dst = out / f'{n:04d}.mp3'
            _ffmpeg_encode(['-i', str(tmp / f'{n:04d}.wav')], dst, trim)
            _, delay, pad, samples = parse_mp3_gapless(dst.read_bytes())
            clips[key] = [n, samples, delay, pad]
    pause = _make_pause(out, len(ids) + 1)
    _write_index(out, {
        'format': 1,
        'lang': 'ar',
        'source': 'chessmind_generated',
        'generator': 'Windows OneCore TTS (Microsoft Hoda, offline) via winrt_tts.ps1',
        'rate': 44100,
    }, clips, pause)
    print(f'ar: {len(clips)} clips')


if __name__ == '__main__':
    if len(sys.argv) >= 4 and sys.argv[1] == 'en':
        build_en(Path(sys.argv[2]), Path(sys.argv[3]))
    elif len(sys.argv) >= 2 and sys.argv[1] == 'ar':
        build_ar()
    else:
        print(__doc__)
        sys.exit(2)
