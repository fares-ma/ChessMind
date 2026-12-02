using System.Net;
using System.Text;
using ChessMind.Core.Data;
using ChessMind.Core.Services;
using Xunit;

namespace ChessMind.Core.Tests;

public class V3FeaturesTests
{
    [Fact]
    public void LearningRoadmapData_Has_Six_Bilingual_Stages()
    {
        Assert.Equal(6, LearningRoadmapData.Stages.Count);
        foreach (LearningStage stage in LearningRoadmapData.Stages)
        {
            Assert.False(string.IsNullOrWhiteSpace(stage.Id));
            Assert.False(string.IsNullOrWhiteSpace(stage.TitleAr));
            Assert.False(string.IsNullOrWhiteSpace(stage.TitleEn));
            Assert.False(string.IsNullOrWhiteSpace(stage.ActionKey));
        }
    }

    [Fact]
    public async Task ExternalAiCoachService_Supports_Gemini_OpenAI_Claude_And_Custom_Safely()
    {
        string capturedAuth = string.Empty;
        string capturedUrl = string.Empty;

        var handler = new CaptureHandler(req =>
        {
            capturedUrl = req.RequestUri?.ToString() ?? string.Empty;
            capturedAuth = req.Headers.Authorization?.ToString() ?? string.Empty;

            if (capturedUrl.Contains("generativelanguage.googleapis.com"))
            {
                return (HttpStatusCode.OK, """{"candidates":[{"content":{"parts":[{"text":"Play Nf3 to develop and attack e5."}]}}]}""");
            }
            if (capturedUrl.Contains("anthropic.com"))
            {
                return (HttpStatusCode.OK, """{"content":[{"type":"text","text":"Control d5 and castle early."}]}""");
            }
            if (capturedUrl.Contains("unauthorized"))
            {
                return (HttpStatusCode.Unauthorized, """{"error":"bad key"}""");
            }
            return (HttpStatusCode.OK, """{"choices":[{"message":{"content":"Strong central tension."}}]}""");
        });

        var svc = new ExternalAiCoachService(new HttpClient(handler));
        var ctx = new AiCoachPositionContext("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1", "e5", "c5", "+0.2");

        ExternalAiReply g = await svc.AskCoachAsync(new ExternalAiConfig(ExternalAiProvider.Gemini, "gem-key"), ctx, "Why?");
        Assert.True(g.Success);
        Assert.Contains("Nf3", g.Text);

        ExternalAiReply o = await svc.AskCoachAsync(new ExternalAiConfig(ExternalAiProvider.OpenAI, "oai-key"), ctx, "Why?");
        Assert.True(o.Success);
        Assert.Equal("Bearer oai-key", capturedAuth);
        Assert.Contains("Strong central", o.Text);

        ExternalAiReply c = await svc.AskCoachAsync(new ExternalAiConfig(ExternalAiProvider.Claude, "cl-key"), ctx, "Why?");
        Assert.True(c.Success);
        Assert.Contains("Control d5", c.Text);

        ExternalAiReply bad = await svc.AskCoachAsync(
            new ExternalAiConfig(ExternalAiProvider.CustomOpenAiCompatible, "bad", "m", "https://unauthorized.local/v1/chat/completions"),
            ctx,
            "Why?");
        Assert.False(bad.Success);
        Assert.NotNull(bad.ErrorMessage);
    }

    [Fact]
    public void ResponsiveLayoutCalculator_Adapts_Correctly_For_Phones_And_10Inch_Tablets()
    {
        // iPhone SE (375x667) -> Stacked, compact crisp board
        BoardLayoutMetrics se = ResponsiveLayoutCalculator.ComputeBoardLayout(375, 667, 28);
        Assert.False(se.IsSplitSideBySide);
        Assert.InRange(se.BoardSize, 290, 340);

        // iPhone 15 / 16 Portrait (390x844) -> Stacked vertical
        BoardLayoutMetrics iphone = ResponsiveLayoutCalculator.ComputeBoardLayout(390, 844, 28);
        Assert.False(iphone.IsSplitSideBySide);
        Assert.InRange(iphone.BoardSize, 310, 360);

        // 10-inch Tablet Portrait (800x1280) -> Stacked cleanly (width < height) so neither column is crushed
        BoardLayoutMetrics tabletPort = ResponsiveLayoutCalculator.ComputeBoardLayout(800, 1280, 28);
        Assert.False(tabletPort.IsSplitSideBySide);
        Assert.InRange(tabletPort.BoardSize, 500, 580);

        // 10-inch Tablet Landscape (1280x800) -> Side-by-side split with generous large board
        BoardLayoutMetrics tabletLand = ResponsiveLayoutCalculator.ComputeBoardLayout(1280, 800, 28);
        Assert.True(tabletLand.IsSplitSideBySide);
        Assert.InRange(tabletLand.BoardSize, 560, 620);
    }

    private sealed class CaptureHandler(Func<HttpRequestMessage, (HttpStatusCode Code, string Body)> fn) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var (code, body) = fn(request);
            return Task.FromResult(new HttpResponseMessage(code)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
        }
    }
}
