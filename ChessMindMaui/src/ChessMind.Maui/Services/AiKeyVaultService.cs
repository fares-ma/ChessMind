using Microsoft.Maui.Storage;

namespace ChessMind.Maui.Services;

/// <summary>
/// Stores optional user-supplied external AI API keys in platform Keychain / Keystore
/// (via MAUI SecureStorage) with an in-memory cache and safe handling on unpackaged Windows.
/// </summary>
public sealed class AiKeyVaultService
{
    private const string KeySlot = "fares_chess_external_ai_api_key";
    private const string ServerKeySlot = "fares_chess_server_api_key";
    private string? _cachedKey;
    private bool _loaded;
    private string? _cachedServerKey;
    private bool _serverLoaded;

    public async Task<string> GetApiKeyAsync()
    {
        if (_loaded) return _cachedKey ?? string.Empty;

        try
        {
            string? val = await SecureStorage.Default.GetAsync(KeySlot);
            _cachedKey = val ?? string.Empty;
        }
        catch
        {
            // Fallback for unpackaged desktop testing environments where SecureStorage may throw
            _cachedKey = Preferences.Default.Get("fares_ai_key_fallback", string.Empty);
        }

        _loaded = true;
        return _cachedKey;
    }

    public async Task SetApiKeyAsync(string? key)
    {
        string clean = (key ?? string.Empty).Trim();
        _cachedKey = clean;
        _loaded = true;

        try
        {
            if (string.IsNullOrEmpty(clean))
            {
                SecureStorage.Default.Remove(KeySlot);
                Preferences.Default.Remove("fares_ai_key_fallback");
            }
            else
            {
                await SecureStorage.Default.SetAsync(KeySlot, clean);
            }
        }
        catch
        {
            if (string.IsNullOrEmpty(clean))
                Preferences.Default.Remove("fares_ai_key_fallback");
            else
                Preferences.Default.Set("fares_ai_key_fallback", clean);
        }
    }

    public Task ClearApiKeyAsync() => SetApiKeyAsync(string.Empty);

    public async Task<string> GetServerApiKeyAsync()
    {
        if (_serverLoaded) return _cachedServerKey ?? string.Empty;
        try
        {
            string? val = await SecureStorage.Default.GetAsync(ServerKeySlot);
            _cachedServerKey = val ?? string.Empty;
        }
        catch
        {
            _cachedServerKey = Preferences.Default.Get("fares_server_key_fallback", string.Empty);
        }
        _serverLoaded = true;
        return _cachedServerKey;
    }

    public async Task SetServerApiKeyAsync(string? key)
    {
        string clean = (key ?? string.Empty).Trim();
        _cachedServerKey = clean;
        _serverLoaded = true;
        try
        {
            if (string.IsNullOrEmpty(clean))
            {
                SecureStorage.Default.Remove(ServerKeySlot);
                Preferences.Default.Remove("fares_server_key_fallback");
            }
            else
            {
                await SecureStorage.Default.SetAsync(ServerKeySlot, clean);
            }
        }
        catch
        {
            if (string.IsNullOrEmpty(clean))
                Preferences.Default.Remove("fares_server_key_fallback");
            else
                Preferences.Default.Set("fares_server_key_fallback", clean);
        }
    }
}
