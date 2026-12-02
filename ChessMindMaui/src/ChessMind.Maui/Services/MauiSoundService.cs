using ChessMind.Core.Services;
using Microsoft.Maui.Devices;
#if WINDOWS
using System.Runtime.InteropServices;
#endif

namespace ChessMind.Maui.Services;

public sealed class MauiSoundService
{
    private readonly AppStateService _state;
    private readonly Dictionary<SoundType, byte[]> _wavCache = new();
    private readonly object _sync = new();

    public MauiSoundService(AppStateService state)
    {
        _state = state;
        _ = Task.Run(PrewarmSounds);
    }

    private void PrewarmSounds()
    {
        foreach (SoundType t in Enum.GetValues<SoundType>())
        {
            _ = GetOrSynthesizeWav(t);
        }
    }

#if IOS || MACCATALYST
    private bool _audioSessionConfigured;
    private readonly List<AVFoundation.AVAudioPlayer> _activePlayers = [];
#elif ANDROID
    private Android.Media.AudioTrack? _activeTrack;
#elif WINDOWS
    private readonly Dictionary<SoundType, GCHandle> _pinnedHandles = new();

    private const uint SndAsync = 0x0001;
    private const uint SndNoDefault = 0x0002;
    private const uint SndMemory = 0x0004;

    [DllImport("winmm.dll", SetLastError = true)]
    private static extern bool PlaySound(IntPtr pszSound, IntPtr hmod, uint fdwSound);
#endif

    public void Play(SoundType type)
    {
        if (_state.HapticsEnabled)
        {
            TriggerHaptic(type);
        }

        if (!_state.SoundEnabled)
        {
            return;
        }

        try
        {
            byte[] wav = GetOrSynthesizeWav(type);
            PlayNativeWav(type, wav);
        }
        catch
        {
            // Ignore platform audio failures on unsupported/headless environments
        }
    }

    private byte[] GetOrSynthesizeWav(SoundType type)
    {
        lock (_sync)
        {
            if (!_wavCache.TryGetValue(type, out byte[]? wav))
            {
                wav = SoundSynthesizer.SynthesizeWav(type);
                _wavCache[type] = wav;
            }
            return wav;
        }
    }

    private static void TriggerHaptic(SoundType type)
    {
        try
        {
            if (!HapticFeedback.Default.IsSupported)
            {
                return;
            }

            HapticFeedbackType haptic = type switch
            {
                SoundType.Capture or SoundType.Check or SoundType.Wrong or SoundType.GameEnd => HapticFeedbackType.LongPress,
                _ => HapticFeedbackType.Click,
            };

            HapticFeedback.Default.Perform(haptic);
        }
        catch
        {
            // Ignore haptics errors on unsupported devices
        }
    }

    private void PlayNativeWav(SoundType type, byte[] wav)
    {
#if IOS || MACCATALYST
        if (!_audioSessionConfigured)
        {
            AVFoundation.AVAudioSession.SharedInstance().SetCategory(
                AVFoundation.AVAudioSessionCategory.Ambient);
            _audioSessionConfigured = true;
        }

        using var data = Foundation.NSData.FromArray(wav);
        AVFoundation.AVAudioPlayer? player = AVFoundation.AVAudioPlayer.FromData(data, out _);
        if (player is null) return;

        lock (_sync)
        {
            _activePlayers.Add(player);
            if (_activePlayers.Count > 4)
            {
                var oldest = _activePlayers[0];
                _activePlayers.RemoveAt(0);
                oldest.Stop();
                oldest.Dispose();
            }
        }

        player.FinishedPlaying += (_, _) =>
        {
            lock (_sync)
            {
                _activePlayers.Remove(player);
            }
            player.Dispose();
        };
        player.Play();
#elif ANDROID
        const int wavHeaderBytes = 44;
        if (wav.Length <= wavHeaderBytes) return;

        int pcmLength = wav.Length - wavHeaderBytes;
        int sampleRate = BitConverter.ToInt32(wav, 24);
        if (sampleRate <= 0) sampleRate = 16000;

        lock (_sync)
        {
            if (_activeTrack is not null)
            {
                try
                {
                    _activeTrack.Stop();
                }
                catch
                {
                }
                _activeTrack.Release();
                _activeTrack.Dispose();
                _activeTrack = null;
            }

#pragma warning disable CA1422, CS0618
            var track = new Android.Media.AudioTrack(
                Android.Media.Stream.Music,
                sampleRate,
                Android.Media.ChannelOut.Mono,
                Android.Media.Encoding.Pcm16bit,
                pcmLength,
                Android.Media.AudioTrackMode.Static);
#pragma warning restore CA1422, CS0618

            track.Write(wav, wavHeaderBytes, pcmLength);
            track.Play();
            _activeTrack = track;
        }
#elif WINDOWS
        IntPtr ptr;
        lock (_sync)
        {
            if (!_pinnedHandles.TryGetValue(type, out GCHandle handle) || !handle.IsAllocated)
            {
                handle = GCHandle.Alloc(wav, GCHandleType.Pinned);
                _pinnedHandles[type] = handle;
            }
            ptr = handle.AddrOfPinnedObject();
        }

        if (ptr != IntPtr.Zero)
        {
            PlaySound(ptr, IntPtr.Zero, SndMemory | SndAsync | SndNoDefault);
        }
#else
        _ = type;
        _ = wav;
#endif
    }
}
