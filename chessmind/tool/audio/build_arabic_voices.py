#!/usr/bin/env python3
"""Build ChessMind Arabic voiced game-review packs (`ar` + `ar_eg`).

Supports:
  * Stage 1 (`--synthesize-only`): renders raw audio clips via Edge TTS
    (`ar-SA-HamedNeural` for Fusha `ar`, `ar-EG-ShakirNeural` for Egyptian
    `ar_eg`) using asyncio + Semaphore(5) + retry + skip-if-exists, or via
    optional `gemini` / `elevenlabs` providers when API keys are set.
  * Stage 2 (`--encode-only` or all-in-one when `edge_tts` & `ffmpeg` are
    in the same environment): trims silence, loudness-normalises (`-17 LUFS`),
    encodes CBR 48 kbps mono 44.1 kHz MP3 with LAME gapless tags via
    `imageio_ffmpeg` / system `ffmpeg`, guarantees every clip > 0.2s, and
    writes `assets/audio/review_voice/<lang>/index.json`.

Run synthesis in `chessmind-tts:latest` and encoding via `imageio_ffmpeg`:
  docker run --rm -v <repo>:/work -w /work/chessmind chessmind-tts:latest \\
      python3 tool/audio/build_arabic_voices.py --pack all --synthesize-only --raw-dir build/tts_raw
  uv run --offline --python 3.12 --with imageio-ffmpeg python \\
      tool/audio/build_arabic_voices.py --pack all --encode-only --raw-dir build/tts_raw
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
VOICE_ROOT = REPO / 'assets' / 'audio' / 'review_voice'
AR_PHRASES_DART = REPO / 'lib' / 'core' / 'audio' / 'review_voice' / 'arabic_review_phrases.dart'
FRAME_SAMPLES = 1152
MIN_SAMPLES = int(44100 * 0.22)  # > 0.20s required by qa_e_audio_review_voice_test

PACK_CONFIG = {
    'ar': {
        'const': 'kArabicReviewPhrases',
        'edge_voice': 'ar-SA-HamedNeural',
        'edge_rate': '+18%',
        'label': 'Arabic Fusha (ar-SA-HamedNeural, rate=+18%)',
    },
    'ar_eg': {
        'const': 'kArabicEgyptianReviewPhrases',
        'edge_voice': 'ar-EG-ShakirNeural',
        'edge_rate': '+18%',
        'label': 'Egyptian Arabic (ar-EG-ShakirNeural, rate=+18%)',
    },
}


def resolve_ffmpeg() -> str:
    env = os.environ.get('FFMPEG') or shutil.which('ffmpeg')
    if env:
        return env
    try:
        import imageio_ffmpeg  # type: ignore
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return 'ffmpeg'


def parse_dart_phrase_map(const_name: str) -> dict[str, str]:
    text = AR_PHRASES_DART.read_text(encoding='utf-8')
    start = text.index(const_name)
    end = text.index('};', start)
    return dict(re.findall(r"'([^']+)':\s*'([^']*)'", text[start:end]))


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


def _ffmpeg_encode(ffmpeg: str, src_args: list[str], dst: Path, filters: str | None) -> None:
    cmd = [ffmpeg, '-hide_banner', '-loglevel', 'error', '-y', *src_args]
    if filters:
        cmd += ['-af', filters]
    cmd += [
        '-ac', '1', '-ar', '44100', '-c:a', 'libmp3lame', '-b:a', '48k',
        '-write_id3v1', '0', '-id3v2_version', '0', str(dst),
    ]
    subprocess.run(cmd, check=True)


def _make_pause(ffmpeg: str, out: Path, file_id: int, seconds: float = 0.16) -> list:
    dst = out / f'{file_id:04d}.mp3'
    _ffmpeg_encode(
        ffmpeg,
        ['-f', 'lavfi', '-t', str(seconds), '-i', 'anullsrc=r=44100:cl=mono'],
        dst,
        None,
    )
    _, delay, pad, samples = parse_mp3_gapless(dst.read_bytes())
    return [file_id, samples, delay, pad]


async def _synth_edge_pack(pack: str, raw_dir: Path, overwrite: bool) -> None:
    import edge_tts  # type: ignore

    cfg = PACK_CONFIG[pack]
    phrases = parse_dart_phrase_map(cfg['const'])
    pack_raw = raw_dir / pack
    pack_raw.mkdir(parents=True, exist_ok=True)
    sem = asyncio.Semaphore(2)

    async def render_one(idx: int, key: str, text: str) -> None:
        out_path = pack_raw / f'{idx:04d}.mp3'
        if out_path.exists() and out_path.stat().st_size > 256 and not overwrite:
            return
        async with sem:
            last_err: Exception | None = None
            for attempt in range(1, 7):
                try:
                    comm = edge_tts.Communicate(
                        text=text,
                        voice=cfg['edge_voice'],
                        rate=cfg['edge_rate'],
                    )
                    tmp_path = pack_raw / f'{idx:04d}.tmp.mp3'
                    await comm.save(str(tmp_path))
                    if tmp_path.stat().st_size < 256:
                        raise RuntimeError(f'empty audio for {key}')
                    tmp_path.replace(out_path)
                    return
                except Exception as exc:
                    last_err = exc
                    await asyncio.sleep(0.8 * attempt)
            raise RuntimeError(f'failed synthesizing {pack}/{key}: {last_err}')

    tasks = [render_one(n, k, v) for n, (k, v) in enumerate(phrases.items(), start=1)]
    await asyncio.gather(*tasks)
    print(f'[synth:edge] {pack}: {len(phrases)} raw clips ready in {pack_raw}')


def _resolve_elevenlabs_voice(pack: str, voice_ar: str | None, voice_ar_eg: str | None) -> str | None:
    if pack == 'ar':
        return (
            voice_ar
            or os.environ.get('ELEVENLABS_VOICE_ID_AR')
            or os.environ.get('ELEVENLABS_VOICE_ID')
        )
    return (
        voice_ar_eg
        or os.environ.get('ELEVENLABS_VOICE_ID_AR_EG')
        or os.environ.get('ELEVENLABS_VOICE_ID')
    )


def _synth_elevenlabs_pack(
    pack: str,
    raw_dir: Path,
    overwrite: bool,
    *,
    model_id: str = 'eleven_multilingual_v2',
    voice_ar: str | None = None,
    voice_ar_eg: str | None = None,
    only_keys: set[str] | None = None,
) -> None:
    api_key = os.environ.get('ELEVENLABS_API_KEY')
    voice_id = _resolve_elevenlabs_voice(pack, voice_ar, voice_ar_eg)
    if not api_key or not voice_id:
        raise SystemExit(
            'ELEVENLABS_API_KEY and a voice ID (--voice-ar / --voice-ar-eg or '
            'ELEVENLABS_VOICE_ID_AR / ELEVENLABS_VOICE_ID_AR_EG / ELEVENLABS_VOICE_ID) '
            'are required for --provider elevenlabs'
        )
    cfg = PACK_CONFIG[pack]
    phrases = parse_dart_phrase_map(cfg['const'])
    pack_raw = raw_dir / pack
    pack_raw.mkdir(parents=True, exist_ok=True)
    rendered = 0
    for n, (key, text) in enumerate(phrases.items(), start=1):
        if only_keys is not None and key not in only_keys:
            continue
        out_path = pack_raw / f'{n:04d}.mp3'
        if out_path.exists() and out_path.stat().st_size > 256 and not overwrite:
            continue
        payload = json.dumps({
            'text': text,
            'model_id': model_id,
            'voice_settings': {
                'stability': 0.55,
                'similarity_boost': 0.78,
                'style': 0.15,
                'use_speaker_boost': True,
            },
        }).encode('utf-8')
        last_err: Exception | None = None
        for attempt in range(1, 5):
            req = urllib.request.Request(
                f'https://api.elevenlabs.io/v1/text-to-speech/{voice_id}?output_format=mp3_44100_128',
                data=payload,
                headers={
                    'xi-api-key': api_key,
                    'Content-Type': 'application/json',
                    'Accept': 'audio/mpeg',
                },
                method='POST',
            )
            try:
                with urllib.request.urlopen(req, timeout=45) as resp:
                    audio = resp.read()
                if len(audio) < 256:
                    raise RuntimeError(f'empty audio response for {pack}/{key}')
                tmp_path = pack_raw / f'{n:04d}.tmp.mp3'
                tmp_path.write_bytes(audio)
                tmp_path.replace(out_path)
                rendered += 1
                last_err = None
                break
            except urllib.error.HTTPError as exc:
                body = exc.read().decode('utf-8', errors='replace')
                if exc.code in (401, 402, 403):
                    raise SystemExit(
                        f'ElevenLabs HTTP {exc.code} on {pack}/{key} (voice={voice_id}, model={model_id}): {body}'
                    )
                last_err = RuntimeError(f'HTTP {exc.code}: {body}')
                if exc.code == 429 or exc.code >= 500:
                    time.sleep(1.5 * attempt)
                    continue
                raise SystemExit(f'ElevenLabs error on {pack}/{key}: {last_err}')
            except Exception as exc:
                last_err = exc
                time.sleep(1.2 * attempt)
        if last_err is not None:
            raise RuntimeError(f'failed synthesizing {pack}/{key}: {last_err}')
    print(
        f'[synth:elevenlabs] {pack}: rendered {rendered} clips '
        f'(voice={voice_id}, model={model_id}) in {pack_raw}'
    )


def _synth_gemini_pack(pack: str, raw_dir: Path, overwrite: bool) -> None:
    api_key = os.environ.get('GEMINI_API_KEY')
    if not api_key:
        raise SystemExit('GEMINI_API_KEY env var is required for --provider gemini')
    raise SystemExit(
        'Gemini native audio TTS endpoint requires google-genai SDK; '
        'install google-genai or run with --provider edge (default).'
    )


def _encode_pack(
    pack: str,
    raw_dir: Path,
    provider: str,
    *,
    generator_label: str | None = None,
) -> None:
    ffmpeg = resolve_ffmpeg()
    cfg = PACK_CONFIG[pack]
    phrases = parse_dart_phrase_map(cfg['const'])
    pack_raw = raw_dir / pack
    out = VOICE_ROOT / pack
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    base_filter = (
        'silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.03,'
        'areverse,silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.05,'
        'areverse,loudnorm=I=-17:TP=-2:LRA=11,aresample=44100'
    )
    clips: dict[str, list] = {}
    padded_count = 0
    for n, key in enumerate(phrases, start=1):
        src = pack_raw / f'{n:04d}.mp3'
        if not src.exists():
            raise FileNotFoundError(f'Missing synthesized clip: {src} ({key})')
        dst = out / f'{n:04d}.mp3'
        _ffmpeg_encode(ffmpeg, ['-i', str(src)], dst, base_filter)
        _, delay, pad, samples = parse_mp3_gapless(dst.read_bytes())
        if samples < MIN_SAMPLES:
            pad_sec = (MIN_SAMPLES - samples) / 44100.0 + 0.04
            _ffmpeg_encode(
                ffmpeg,
                ['-i', str(src)],
                dst,
                f'{base_filter},apad=pad_dur={pad_sec:.3f}',
            )
            _, delay, pad, samples = parse_mp3_gapless(dst.read_bytes())
            padded_count += 1
        clips[key] = [n, samples, delay, pad]

    pause = _make_pause(ffmpeg, out, len(phrases) + 1)
    payload = {
        'format': 1,
        'lang': pack,
        'source': 'chessmind_generated',
        'generator': generator_label or f'{provider}: {cfg["label"]}',
        'rate': 44100,
        'clips': clips,
        'pause': pause,
    }
    (out / 'index.json').write_text(
        json.dumps(payload, ensure_ascii=False, separators=(',', ':'), sort_keys=False),
        encoding='utf-8',
    )
    print(f'[encode] {pack}: {len(clips)} clips written to {out} (min-length padded: {padded_count})')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pack', choices=['ar', 'ar_eg', 'all'], default='all')
    parser.add_argument('--provider', choices=['edge', 'gemini', 'elevenlabs'], default='edge')
    parser.add_argument('--model-id', default='eleven_multilingual_v2')
    parser.add_argument('--voice-ar', default=None)
    parser.add_argument('--voice-ar-eg', default=None)
    parser.add_argument('--keys', default=None, help='Optional comma-separated phrase keys to synthesize')
    parser.add_argument('--raw-dir', type=Path, default=REPO / 'build' / 'tts_raw')
    parser.add_argument('--synthesize-only', action='store_true')
    parser.add_argument('--encode-only', action='store_true')
    parser.add_argument('--overwrite', action='store_true')
    args = parser.parse_args()

    packs = ['ar', 'ar_eg'] if args.pack == 'all' else [args.pack]
    only_keys = {k.strip() for k in args.keys.split(',') if k.strip()} if args.keys else None

    if not args.encode_only:
        for p in packs:
            if args.provider == 'edge':
                asyncio.run(_synth_edge_pack(p, args.raw_dir, args.overwrite))
            elif args.provider == 'elevenlabs':
                _synth_elevenlabs_pack(
                    p,
                    args.raw_dir,
                    args.overwrite,
                    model_id=args.model_id,
                    voice_ar=args.voice_ar,
                    voice_ar_eg=args.voice_ar_eg,
                    only_keys=only_keys,
                )
            else:
                _synth_gemini_pack(p, args.raw_dir, args.overwrite)

    if not args.synthesize_only:
        for p in packs:
            gen_label = None
            if args.provider == 'elevenlabs':
                vid = _resolve_elevenlabs_voice(p, args.voice_ar, args.voice_ar_eg) or 'custom'
                gen_label = f'elevenlabs ({args.model_id}, voice={vid})'
            _encode_pack(p, args.raw_dir, args.provider, generator_label=gen_label)


if __name__ == '__main__':
    main()
