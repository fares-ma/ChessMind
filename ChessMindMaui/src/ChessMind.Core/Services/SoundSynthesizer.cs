using System.Text;

namespace ChessMind.Core.Services;

public enum SoundType
{
    Move,
    Capture,
    Castle,
    Check,
    Correct,
    Wrong,
    GameEnd,
}

public static class SoundSynthesizer
{
    private const int SampleRate = 16_000;
    private const short Channels = 1;
    private const short BitsPerSample = 16;

    public static byte[] SynthesizeWav(SoundType type)
    {
        float[] samples = type switch
        {
            SoundType.Move => RenderMove(),
            SoundType.Capture => RenderCapture(),
            SoundType.Castle => RenderCastle(),
            SoundType.Check => RenderCheck(),
            SoundType.Correct => RenderCorrect(),
            SoundType.Wrong => RenderWrong(),
            SoundType.GameEnd => RenderGameEnd(),
            _ => RenderMove(),
        };

        return EncodePcm16Wav(samples);
    }

    private static float[] RenderMove()
    {
        // Crisp hardwood tap + filtered impact transient
        float[] body = RenderTone(durationMs: 68, freqStart: 255.0, freqEnd: 125.0, decayRate: 44.0, amplitude: 0.62, harmonicMix: 0.28);
        return OverlayWoodTransient(body, strength: 0.36, seed: 17);
    }

    private static float[] RenderCapture()
    {
        // Sharp wooden clack followed by heavy board resonance
        float[] snap = OverlayWoodTransient(
            RenderTone(durationMs: 42, freqStart: 460.0, freqEnd: 175.0, decayRate: 56.0, amplitude: 0.68, harmonicMix: 0.35),
            strength: 0.45, seed: 31);
        float[] thud = OverlayWoodTransient(
            RenderTone(durationMs: 74, freqStart: 195.0, freqEnd: 92.0, decayRate: 36.0, amplitude: 0.74, harmonicMix: 0.30),
            strength: 0.22, seed: 53);
        return ConcatWithGap(gapMs: 10, snap, thud);
    }

    private static float[] RenderCastle()
    {
        // Two sequential hardwood piece placements (king + rook)
        float[] kingTap = OverlayWoodTransient(
            RenderTone(durationMs: 60, freqStart: 255.0, freqEnd: 130.0, decayRate: 45.0, amplitude: 0.64, harmonicMix: 0.22),
            strength: 0.34, seed: 71);
        float[] rookTap = OverlayWoodTransient(
            RenderTone(durationMs: 66, freqStart: 220.0, freqEnd: 118.0, decayRate: 40.0, amplitude: 0.68, harmonicMix: 0.25),
            strength: 0.34, seed: 89);
        return ConcatWithGap(gapMs: 40, kingTap, rookTap);
    }

    private static float[] RenderCheck()
    {
        // Urgent two-tone alert ping
        var ping1 = RenderTone(durationMs: 80, freqStart: 620.0, freqEnd: 600.0, decayRate: 24.0, amplitude: 0.65, harmonicMix: 0.20);
        var ping2 = RenderTone(durationMs: 130, freqStart: 880.0, freqEnd: 860.0, decayRate: 18.0, amplitude: 0.75, harmonicMix: 0.22);
        return ConcatWithGap(gapMs: 18, ping1, ping2);
    }

    private static float[] RenderCorrect()
    {
        // Bright ascending major triad chime (C5 -> E5 -> G5)
        var c5 = RenderTone(durationMs: 85, freqStart: 523.25, freqEnd: 523.25, decayRate: 18.0, amplitude: 0.60, harmonicMix: 0.15);
        var e5 = RenderTone(durationMs: 85, freqStart: 659.25, freqEnd: 659.25, decayRate: 18.0, amplitude: 0.64, harmonicMix: 0.15);
        var g5 = RenderTone(durationMs: 165, freqStart: 783.99, freqEnd: 783.99, decayRate: 12.0, amplitude: 0.70, harmonicMix: 0.18);
        return ConcatWithGap(gapMs: 12, c5, e5, g5);
    }

    private static float[] RenderWrong()
    {
        // Descending low buzz/thud
        var tone1 = RenderTone(durationMs: 110, freqStart: 235.0, freqEnd: 205.0, decayRate: 16.0, amplitude: 0.68, harmonicMix: 0.45);
        var tone2 = RenderTone(durationMs: 170, freqStart: 175.0, freqEnd: 135.0, decayRate: 12.0, amplitude: 0.72, harmonicMix: 0.50);
        return ConcatWithGap(gapMs: 16, tone1, tone2);
    }

    private static float[] RenderGameEnd()
    {
        // Concluding 3-note cadence (G4 -> C5 -> E5)
        var g4 = RenderTone(durationMs: 100, freqStart: 392.00, freqEnd: 392.00, decayRate: 14.0, amplitude: 0.60, harmonicMix: 0.18);
        var c5 = RenderTone(durationMs: 110, freqStart: 523.25, freqEnd: 523.25, decayRate: 13.0, amplitude: 0.66, harmonicMix: 0.18);
        var e5 = RenderTone(durationMs: 240, freqStart: 659.25, freqEnd: 659.25, decayRate: 8.5, amplitude: 0.72, harmonicMix: 0.20);
        return ConcatWithGap(gapMs: 22, g4, c5, e5);
    }

    private static float[] RenderTone(
        int durationMs,
        double freqStart,
        double freqEnd,
        double decayRate,
        double amplitude,
        double harmonicMix)
    {
        int count = Math.Max(1, (SampleRate * durationMs) / 1000);
        var samples = new float[count];
        double attackSec = Math.Min(0.004, (durationMs / 1000.0) * 0.15);
        double durationSec = count / (double)SampleRate;
        double phase = 0.0;

        for (int i = 0; i < count; i++)
        {
            double t = i / (double)SampleRate;
            double progress = i / (double)count;
            double freq = freqStart + ((freqEnd - freqStart) * progress);

            phase += (2.0 * Math.PI * freq) / SampleRate;
            double wave = Math.Sin(phase) + (harmonicMix * Math.Sin(phase * 2.0));
            double norm = 1.0 + harmonicMix;

            double attackEnv = t < attackSec ? (t / attackSec) : 1.0;
            double decayEnv = Math.Exp(-decayRate * t);
            double tailFade = (durationSec - t) < 0.004 ? Math.Max(0.0, (durationSec - t) / 0.004) : 1.0;

            samples[i] = (float)((wave / norm) * amplitude * attackEnv * decayEnv * tailFade);
        }

        return samples;
    }

    private static float[] OverlayWoodTransient(float[] body, double strength, uint seed)
    {
        // Deterministic short high-frequency filtered noise burst (~7 ms) for realistic wooden contact
        int clickSamples = Math.Min(body.Length, (SampleRate * 8) / 1000);
        uint state = seed == 0 ? 1u : seed;
        double lp = 0.0;
        for (int i = 0; i < clickSamples; i++)
        {
            state = (state * 1664525u) + 1013904223u;
            double white = ((state >> 16) / 32768.0) - 1.0;
            lp = (0.55 * lp) + (0.45 * white);
            double env = Math.Exp(-i / (clickSamples * 0.28));
            body[i] = Math.Clamp(body[i] + (float)(lp * env * strength), -1.0f, 1.0f);
        }
        return body;
    }

    private static float[] ConcatWithGap(int gapMs, params float[][] segments)
    {
        int gapSamples = Math.Max(0, (SampleRate * gapMs) / 1000);
        int totalLength = 0;
        for (int i = 0; i < segments.Length; i++)
        {
            totalLength += segments[i].Length;
            if (i + 1 < segments.Length) totalLength += gapSamples;
        }

        var combined = new float[totalLength];
        int offset = 0;
        for (int i = 0; i < segments.Length; i++)
        {
            Array.Copy(segments[i], 0, combined, offset, segments[i].Length);
            offset += segments[i].Length;
            if (i + 1 < segments.Length) offset += gapSamples;
        }
        return combined;
    }

    private static byte[] EncodePcm16Wav(float[] samples)
    {
        int dataSize = samples.Length * (BitsPerSample / 8);
        int byteRate = SampleRate * Channels * (BitsPerSample / 8);
        short blockAlign = (short)(Channels * (BitsPerSample / 8));

        using var ms = new MemoryStream(44 + dataSize);
        using var writer = new BinaryWriter(ms, Encoding.ASCII, leaveOpen: true);

        // RIFF header
        writer.Write("RIFF"u8);
        writer.Write(36 + dataSize);
        writer.Write("WAVE"u8);

        // fmt subchunk
        writer.Write("fmt "u8);
        writer.Write(16); // Subchunk1Size for PCM
        writer.Write((short)1); // AudioFormat = 1 (PCM)
        writer.Write(Channels);
        writer.Write(SampleRate);
        writer.Write(byteRate);
        writer.Write(blockAlign);
        writer.Write(BitsPerSample);

        // data subchunk
        writer.Write("data"u8);
        writer.Write(dataSize);

        for (int i = 0; i < samples.Length; i++)
        {
            float clamped = Math.Clamp(samples[i], -1.0f, 1.0f);
            short pcm = (short)Math.Round(clamped * short.MaxValue);
            writer.Write(pcm);
        }

        writer.Flush();
        return ms.ToArray();
    }
}
