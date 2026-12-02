using System.Buffers;
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;

namespace ChessMind.Core.Services;

public enum ExternalAiProvider
{
    None = 0,
    Gemini = 1,
    OpenAI = 2,
    Claude = 3,
    CustomOpenAiCompatible = 4,
}

public sealed record ExternalAiConfig(
    ExternalAiProvider Provider,
    string ApiKey,
    string? Model = null,
    string? CustomEndpoint = null);

public sealed record AiCoachPositionContext(
    string Fen,
    string? PlayedSan = null,
    string? BestMoveSan = null,
    string? EvaluationText = null,
    IReadOnlyList<string>? PvMoves = null,
    string? OfflineSummary = null,
    bool IsArabic = true);

public sealed record ExternalAiReply(
    bool Success,
    string Text,
    string? ErrorMessage = null);

/// <summary>
/// Optional BYOK (Bring Your Own Key) AI chess tutor supporting Gemini, OpenAI, Claude,
/// and OpenAI-compatible endpoints (Groq / OpenRouter / DeepSeek / Ollama).
/// Uses Utf8JsonWriter + JsonDocument exclusively for 100% NativeAOT &amp; IL-trimming safety.
/// </summary>
public sealed class ExternalAiCoachService
{
    private readonly HttpClient _http;

    public ExternalAiCoachService(HttpClient? httpClient = null)
    {
        _http = httpClient ?? new HttpClient { Timeout = TimeSpan.FromSeconds(18) };
        if (!_http.DefaultRequestHeaders.UserAgent.Any())
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("FaresChess/3.0");
    }

    public static string DefaultModelFor(ExternalAiProvider provider) => provider switch
    {
        ExternalAiProvider.Gemini => "gemini-2.5-flash",
        ExternalAiProvider.OpenAI => "gpt-4o-mini",
        ExternalAiProvider.Claude => "claude-3-5-haiku-latest",
        ExternalAiProvider.CustomOpenAiCompatible => "llama-3.3-70b-versatile",
        _ => string.Empty,
    };

    public async Task<ExternalAiReply> TestConnectionAsync(
        ExternalAiConfig config,
        bool isArabic,
        CancellationToken ct = default)
    {
        var probeCtx = new AiCoachPositionContext(
            Fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
            BestMoveSan: "e5 / c5",
            EvaluationText: "+0.2",
            IsArabic: isArabic);

        string q = isArabic
            ? "أكد جاهزيتك في جملة قصيرة: لماذا يُفضّل اللعب بالوسط بعد 1.e4؟"
            : "Confirm connection in one short sentence: why contest the center after 1.e4?";

        return await AskCoachAsync(config, probeCtx, q, ct).ConfigureAwait(false);
    }

    public async Task<ExternalAiReply> AskCoachAsync(
        ExternalAiConfig config,
        AiCoachPositionContext context,
        string userQuestion,
        CancellationToken ct = default)
    {
        if (config.Provider == ExternalAiProvider.None || string.IsNullOrWhiteSpace(config.ApiKey))
        {
            return new ExternalAiReply(
                false,
                string.Empty,
                context.IsArabic ? "لم يتم إدخال مفتاح API بعد." : "No AI API key configured.");
        }

        string apiKey = config.ApiKey.Trim();
        string model = string.IsNullOrWhiteSpace(config.Model)
            ? DefaultModelFor(config.Provider)
            : config.Model.Trim();

        string systemPrompt = context.IsArabic
            ? "أنت مدرب شطرنج خبير ولطيف داخل تطبيق فارس الشطرنج. اشرح الفكرة بالعربية الواضحة المختصرة بناءً فقط على معطيات المحرك والوضعية المرفقة دون اختراع نقلات غير قانونية."
            : "You are an insightful, friendly chess coach inside Fares Chess. Explain clearly and concisely grounded strictly in the provided engine data and FEN without inventing illegal moves.";

        string userPrompt = BuildGroundedUserPrompt(context, userQuestion);

        try
        {
            return config.Provider switch
            {
                ExternalAiProvider.Gemini => await SendGeminiAsync(apiKey, model, systemPrompt, userPrompt, context.IsArabic, ct).ConfigureAwait(false),
                ExternalAiProvider.Claude => await SendClaudeAsync(apiKey, model, systemPrompt, userPrompt, context.IsArabic, ct).ConfigureAwait(false),
                ExternalAiProvider.OpenAI => await SendOpenAiCompatibleAsync("https://api.openai.com/v1/chat/completions", apiKey, model, systemPrompt, userPrompt, context.IsArabic, ct).ConfigureAwait(false),
                ExternalAiProvider.CustomOpenAiCompatible => await SendCustomAsync(config.CustomEndpoint, apiKey, model, systemPrompt, userPrompt, context.IsArabic, ct).ConfigureAwait(false),
                _ => new ExternalAiReply(false, string.Empty, "Unsupported provider."),
            };
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            return new ExternalAiReply(false, string.Empty,
                context.IsArabic ? "انتهت مهلة الاتصال بمزود الذكاء الاصطناعي." : "AI provider request timed out.");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            return new ExternalAiReply(false, string.Empty,
                context.IsArabic ? $"تعذر الاتصال: {ex.Message}" : $"Connection error: {ex.Message}");
        }
    }

    private Task<ExternalAiReply> SendCustomAsync(
        string? endpoint,
        string apiKey,
        string model,
        string systemPrompt,
        string userPrompt,
        bool isArabic,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(endpoint) || !Uri.TryCreate(endpoint.Trim(), UriKind.Absolute, out _))
        {
            return Task.FromResult(new ExternalAiReply(
                false,
                string.Empty,
                isArabic ? "يرجى إدخال رابط Endpoint صالح (https://...)." : "Please enter a valid HTTPS endpoint URL."));
        }

        return SendOpenAiCompatibleAsync(endpoint.Trim(), apiKey, model, systemPrompt, userPrompt, isArabic, ct);
    }

    private async Task<ExternalAiReply> SendGeminiAsync(
        string apiKey,
        string model,
        string systemPrompt,
        string userPrompt,
        bool isArabic,
        CancellationToken ct)
    {
        string url = $"https://generativelanguage.googleapis.com/v1beta/models/{Uri.EscapeDataString(model)}:generateContent?key={Uri.EscapeDataString(apiKey)}";

        string payload = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WritePropertyName("systemInstruction");
            w.WriteStartObject();
            w.WritePropertyName("parts");
            w.WriteStartArray();
            w.WriteStartObject();
            w.WriteString("text", systemPrompt);
            w.WriteEndObject();
            w.WriteEndArray();
            w.WriteEndObject();

            w.WritePropertyName("contents");
            w.WriteStartArray();
            w.WriteStartObject();
            w.WriteString("role", "user");
            w.WritePropertyName("parts");
            w.WriteStartArray();
            w.WriteStartObject();
            w.WriteString("text", userPrompt);
            w.WriteEndObject();
            w.WriteEndArray();
            w.WriteEndObject();
            w.WriteEndArray();

            w.WritePropertyName("generationConfig");
            w.WriteStartObject();
            w.WriteNumber("temperature", 0.35);
            w.WriteNumber("maxOutputTokens", 450);
            w.WriteEndObject();
            w.WriteEndObject();
        });

        using var req = new HttpRequestMessage(HttpMethod.Post, url)
        {
            Content = new StringContent(payload, Encoding.UTF8, "application/json"),
        };

        using HttpResponseMessage resp = await _http.SendAsync(req, ct).ConfigureAwait(false);
        string body = await resp.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!resp.IsSuccessStatusCode)
            return new ExternalAiReply(false, string.Empty, FormatHttpError(resp.StatusCode, body, isArabic));

        using JsonDocument doc = JsonDocument.Parse(body);
        if (doc.RootElement.TryGetProperty("candidates", out JsonElement cands) && cands.GetArrayLength() > 0)
        {
            JsonElement cand0 = cands[0];
            if (cand0.TryGetProperty("content", out JsonElement content) &&
                content.TryGetProperty("parts", out JsonElement parts) &&
                parts.GetArrayLength() > 0 &&
                parts[0].TryGetProperty("text", out JsonElement textEl))
            {
                string reply = textEl.GetString()?.Trim() ?? string.Empty;
                return string.IsNullOrEmpty(reply)
                    ? new ExternalAiReply(false, string.Empty, isArabic ? "رد فارغ من Gemini." : "Empty Gemini reply.")
                    : new ExternalAiReply(true, reply);
            }
        }

        return new ExternalAiReply(false, string.Empty, isArabic ? "تنسيق رد Gemini غير متوقع." : "Unexpected Gemini response shape.");
    }

    private async Task<ExternalAiReply> SendOpenAiCompatibleAsync(
        string url,
        string apiKey,
        string model,
        string systemPrompt,
        string userPrompt,
        bool isArabic,
        CancellationToken ct)
    {
        string payload = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteString("model", model);
            w.WriteNumber("temperature", 0.35);
            w.WriteNumber("max_tokens", 450);
            w.WritePropertyName("messages");
            w.WriteStartArray();
            w.WriteStartObject();
            w.WriteString("role", "system");
            w.WriteString("content", systemPrompt);
            w.WriteEndObject();
            w.WriteStartObject();
            w.WriteString("role", "user");
            w.WriteString("content", userPrompt);
            w.WriteEndObject();
            w.WriteEndArray();
            w.WriteEndObject();
        });

        using var req = new HttpRequestMessage(HttpMethod.Post, url)
        {
            Content = new StringContent(payload, Encoding.UTF8, "application/json"),
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);

        using HttpResponseMessage resp = await _http.SendAsync(req, ct).ConfigureAwait(false);
        string body = await resp.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!resp.IsSuccessStatusCode)
            return new ExternalAiReply(false, string.Empty, FormatHttpError(resp.StatusCode, body, isArabic));

        using JsonDocument doc = JsonDocument.Parse(body);
        if (doc.RootElement.TryGetProperty("choices", out JsonElement choices) && choices.GetArrayLength() > 0)
        {
            JsonElement msg = choices[0].GetProperty("message");
            if (msg.TryGetProperty("content", out JsonElement cEl))
            {
                string reply = cEl.GetString()?.Trim() ?? string.Empty;
                return string.IsNullOrEmpty(reply)
                    ? new ExternalAiReply(false, string.Empty, isArabic ? "رد فارغ من المزود." : "Empty reply.")
                    : new ExternalAiReply(true, reply);
            }
        }

        return new ExternalAiReply(false, string.Empty, isArabic ? "تنسيق رد غير متوقع." : "Unexpected response format.");
    }

    private async Task<ExternalAiReply> SendClaudeAsync(
        string apiKey,
        string model,
        string systemPrompt,
        string userPrompt,
        bool isArabic,
        CancellationToken ct)
    {
        string payload = WriteJson(w =>
        {
            w.WriteStartObject();
            w.WriteString("model", model);
            w.WriteNumber("max_tokens", 450);
            w.WriteString("system", systemPrompt);
            w.WritePropertyName("messages");
            w.WriteStartArray();
            w.WriteStartObject();
            w.WriteString("role", "user");
            w.WriteString("content", userPrompt);
            w.WriteEndObject();
            w.WriteEndArray();
            w.WriteEndObject();
        });

        using var req = new HttpRequestMessage(HttpMethod.Post, "https://api.anthropic.com/v1/messages")
        {
            Content = new StringContent(payload, Encoding.UTF8, "application/json"),
        };
        req.Headers.Add("x-api-key", apiKey);
        req.Headers.Add("anthropic-version", "2023-06-01");

        using HttpResponseMessage resp = await _http.SendAsync(req, ct).ConfigureAwait(false);
        string body = await resp.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        if (!resp.IsSuccessStatusCode)
            return new ExternalAiReply(false, string.Empty, FormatHttpError(resp.StatusCode, body, isArabic));

        using JsonDocument doc = JsonDocument.Parse(body);
        if (doc.RootElement.TryGetProperty("content", out JsonElement blocks) && blocks.GetArrayLength() > 0)
        {
            if (blocks[0].TryGetProperty("text", out JsonElement textEl))
            {
                string reply = textEl.GetString()?.Trim() ?? string.Empty;
                return string.IsNullOrEmpty(reply)
                    ? new ExternalAiReply(false, string.Empty, isArabic ? "رد فارغ من Claude." : "Empty Claude reply.")
                    : new ExternalAiReply(true, reply);
            }
        }

        return new ExternalAiReply(false, string.Empty, isArabic ? "تنسيق رد Claude غير متوقع." : "Unexpected Claude response.");
    }

    private static string BuildGroundedUserPrompt(AiCoachPositionContext c, string question)
    {
        var sb = new StringBuilder();
        sb.AppendLine($"FEN: {c.Fen}");
        if (!string.IsNullOrWhiteSpace(c.PlayedSan)) sb.AppendLine($"Played Move: {c.PlayedSan}");
        if (!string.IsNullOrWhiteSpace(c.BestMoveSan)) sb.AppendLine($"Engine Best Move: {c.BestMoveSan}");
        if (!string.IsNullOrWhiteSpace(c.EvaluationText)) sb.AppendLine($"Engine Evaluation: {c.EvaluationText}");
        if (c.PvMoves is { Count: > 0 }) sb.AppendLine($"Principal Variation (UCI): {string.Join(" ", c.PvMoves)}");
        if (!string.IsNullOrWhiteSpace(c.OfflineSummary)) sb.AppendLine($"Local Coach Notes: {c.OfflineSummary}");
        sb.AppendLine($"Student Question: {question}");
        return sb.ToString();
    }

    private static string WriteJson(Action<Utf8JsonWriter> write)
    {
        var buffer = new ArrayBufferWriter<byte>(512);
        using (var writer = new Utf8JsonWriter(buffer))
        {
            write(writer);
        }
        return Encoding.UTF8.GetString(buffer.WrittenSpan);
    }

    private static string FormatHttpError(HttpStatusCode code, string body, bool isArabic)
    {
        int status = (int)code;
        if (status is 401 or 403)
            return isArabic ? "مفتاح API غير صالح أو مرفوض (401/403)." : "Invalid or unauthorized API key (401/403).";
        if (status == 429)
            return isArabic ? "تم تجاوز حد الطلبات أو الرصيد عند المزود (429)." : "Provider rate limit / quota exceeded (429).";

        string snippet = body.Length > 140 ? body[..140] : body;
        return isArabic ? $"خطأ من المزود ({status}): {snippet}" : $"Provider error ({status}): {snippet}";
    }
}
