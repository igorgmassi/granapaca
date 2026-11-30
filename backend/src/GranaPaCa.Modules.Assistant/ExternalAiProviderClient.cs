using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Logging;

namespace GranaPaCa.Modules.Assistant;

internal sealed record ExternalCompletionRequest(
    string Provider,
    string Model,
    string? BaseUrl,
    string? ApiKey,
    string SystemPrompt,
    string UserPrompt);

/// <summary>
/// Typed HTTP client for optional BYOK external/local AI providers (ADR-020).
/// Receives ONLY already-minimized and pseudonymized text from PrivacyPseudonymizer (ADR-023).
/// </summary>
internal sealed class ExternalAiProviderClient(
    HttpClient httpClient,
    ILogger<ExternalAiProviderClient> logger)
{
    internal const int MaxResponseBytes = 2 * 1024 * 1024; // 2 MiB ceiling to prevent memory DoS.

    public async Task<string?> TryCompleteAsync(
        ExternalCompletionRequest request,
        CancellationToken cancellationToken)
    {
        try
        {
            return request.Provider switch
            {
                "openai" => await CallOpenAiCompatibleAsync(
                    request,
                    AssistantProviderPresets.DefaultOpenAiBaseUrl,
                    AssistantProviderPresets.DefaultOpenAiModel,
                    requireApiKey: true,
                    addOpenRouterHeaders: false,
                    cancellationToken),
                "groq" => await CallOpenAiCompatibleAsync(
                    request,
                    AssistantProviderPresets.DefaultGroqBaseUrl,
                    AssistantProviderPresets.DefaultGroqModel,
                    requireApiKey: true,
                    addOpenRouterHeaders: false,
                    cancellationToken),
                "openrouter" => await CallOpenAiCompatibleAsync(
                    request,
                    AssistantProviderPresets.DefaultOpenRouterBaseUrl,
                    AssistantProviderPresets.DefaultOpenRouterModel,
                    requireApiKey: true,
                    addOpenRouterHeaders: true,
                    cancellationToken),
                "openai_compatible" => await CallOpenAiCompatibleAsync(
                    request,
                    AssistantProviderPresets.DefaultOpenAiCompatibleBaseUrl,
                    AssistantProviderPresets.DefaultOpenAiCompatibleModel,
                    requireApiKey: false,
                    addOpenRouterHeaders: false,
                    cancellationToken),
                "anthropic" => await CallAnthropicAsync(request, cancellationToken),
                "google" => await CallGoogleAsync(request, cancellationToken),
                "ollama" => await CallOllamaAsync(request, cancellationToken),
                _ => null
            };
        }
        catch (Exception ex) when (
            ex is HttpRequestException
                or TaskCanceledException
                or JsonException
                or InvalidOperationException
                or FormatException
                or UriFormatException)
        {
            logger.LogWarning(
                "External AI provider '{Provider}' did not return a valid completion; falling back to local financial engine.",
                request.Provider);
            return null;
        }
    }

    private async Task<string?> CallOpenAiCompatibleAsync(
        ExternalCompletionRequest req,
        string? defaultBaseUrl,
        string defaultModel,
        bool requireApiKey,
        bool addOpenRouterHeaders,
        CancellationToken cancellationToken)
    {
        if (!TrySanitizeApiKey(req.ApiKey, requireApiKey, out var apiKey))
        {
            return null;
        }

        if (!TryResolveValidatedBaseUrl(req.Provider, req.BaseUrl, defaultBaseUrl, out var rawBaseUrl))
        {
            return null;
        }

        var endpoint = BuildEndpointUrl(rawBaseUrl, "/chat/completions");
        var model = string.IsNullOrWhiteSpace(req.Model) ? defaultModel : req.Model.Trim();

        using var httpRequest = CreateRequest(req.Provider, endpoint);
        if (apiKey is not null)
        {
            httpRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        }

        if (addOpenRouterHeaders)
        {
            httpRequest.Headers.TryAddWithoutValidation("X-Title", "GranaPaCa");
        }

        var payload = new
        {
            model,
            temperature = 0.1,
            messages = new[]
            {
                new { role = "system", content = req.SystemPrompt },
                new { role = "user", content = req.UserPrompt }
            }
        };
        httpRequest.Content = new StringContent(
            JsonSerializer.Serialize(payload, AssistantFormatting.WebJson),
            Encoding.UTF8,
            "application/json");

        using var doc = await SendAndReadBoundedJsonAsync(httpRequest, cancellationToken);
        if (doc is null)
        {
            return null;
        }

        if (doc.RootElement.TryGetProperty("choices", out var choices) &&
            choices.ValueKind == JsonValueKind.Array &&
            choices.GetArrayLength() > 0 &&
            choices[0].TryGetProperty("message", out var msg) &&
            msg.TryGetProperty("content", out var content) &&
            content.ValueKind == JsonValueKind.String)
        {
            return content.GetString()?.Trim();
        }

        return null;
    }

    private async Task<string?> CallAnthropicAsync(
        ExternalCompletionRequest req,
        CancellationToken cancellationToken)
    {
        if (!TrySanitizeApiKey(req.ApiKey, requireApiKey: true, out var apiKey) || apiKey is null)
        {
            return null;
        }

        if (!TryResolveValidatedBaseUrl(
                req.Provider,
                req.BaseUrl,
                AssistantProviderPresets.DefaultAnthropicBaseUrl,
                out var rawBaseUrl))
        {
            return null;
        }

        var model = string.IsNullOrWhiteSpace(req.Model)
            ? AssistantProviderPresets.DefaultAnthropicModel
            : req.Model.Trim();

        using var httpRequest = CreateRequest(req.Provider, BuildEndpointUrl(rawBaseUrl, "/messages"));
        httpRequest.Headers.Add("x-api-key", apiKey);
        httpRequest.Headers.Add("anthropic-version", "2023-06-01");
        var payload = new
        {
            model,
            max_tokens = 600,
            system = req.SystemPrompt,
            messages = new[]
            {
                new { role = "user", content = req.UserPrompt }
            }
        };
        httpRequest.Content = new StringContent(
            JsonSerializer.Serialize(payload, AssistantFormatting.WebJson),
            Encoding.UTF8,
            "application/json");

        using var doc = await SendAndReadBoundedJsonAsync(httpRequest, cancellationToken);
        if (doc is null)
        {
            return null;
        }

        if (doc.RootElement.TryGetProperty("content", out var contentArr) &&
            contentArr.ValueKind == JsonValueKind.Array &&
            contentArr.GetArrayLength() > 0 &&
            contentArr[0].TryGetProperty("text", out var text) &&
            text.ValueKind == JsonValueKind.String)
        {
            return text.GetString()?.Trim();
        }

        return null;
    }

    private async Task<string?> CallGoogleAsync(
        ExternalCompletionRequest req,
        CancellationToken cancellationToken)
    {
        if (!TrySanitizeApiKey(req.ApiKey, requireApiKey: true, out var apiKey) || apiKey is null)
        {
            return null;
        }

        if (!TryResolveValidatedBaseUrl(
                req.Provider,
                req.BaseUrl,
                AssistantProviderPresets.DefaultGoogleBaseUrl,
                out var rawBaseUrl))
        {
            return null;
        }

        var baseUrl = rawBaseUrl.TrimEnd('/');
        var model = string.IsNullOrWhiteSpace(req.Model)
            ? AssistantProviderPresets.DefaultGoogleModel
            : req.Model.Trim();

        using var httpRequest = CreateRequest(
            req.Provider,
            $"{baseUrl}/models/{Uri.EscapeDataString(model)}:generateContent");
        httpRequest.Headers.Add("x-goog-api-key", apiKey);

        var payload = new
        {
            systemInstruction = new
            {
                parts = new[] { new { text = req.SystemPrompt } }
            },
            contents = new[]
            {
                new
                {
                    role = "user",
                    parts = new[] { new { text = req.UserPrompt } }
                }
            }
        };
        httpRequest.Content = new StringContent(
            JsonSerializer.Serialize(payload, AssistantFormatting.WebJson),
            Encoding.UTF8,
            "application/json");

        using var doc = await SendAndReadBoundedJsonAsync(httpRequest, cancellationToken);
        if (doc is null)
        {
            return null;
        }

        if (doc.RootElement.TryGetProperty("candidates", out var candidates) &&
            candidates.ValueKind == JsonValueKind.Array &&
            candidates.GetArrayLength() > 0 &&
            candidates[0].TryGetProperty("content", out var content) &&
            content.TryGetProperty("parts", out var parts) &&
            parts.ValueKind == JsonValueKind.Array &&
            parts.GetArrayLength() > 0 &&
            parts[0].TryGetProperty("text", out var text) &&
            text.ValueKind == JsonValueKind.String)
        {
            return text.GetString()?.Trim();
        }

        return null;
    }

    private async Task<string?> CallOllamaAsync(
        ExternalCompletionRequest req,
        CancellationToken cancellationToken)
    {
        if (!TryResolveValidatedBaseUrl(
                req.Provider,
                req.BaseUrl,
                AssistantProviderPresets.DefaultOllamaBaseUrl,
                out var rawBaseUrl))
        {
            return null;
        }

        var model = string.IsNullOrWhiteSpace(req.Model)
            ? AssistantProviderPresets.DefaultOllamaModel
            : req.Model.Trim();

        using var httpRequest = CreateRequest(req.Provider, BuildEndpointUrl(rawBaseUrl, "/api/chat"));
        var payload = new
        {
            model,
            stream = false,
            messages = new[]
            {
                new { role = "system", content = req.SystemPrompt },
                new { role = "user", content = req.UserPrompt }
            }
        };
        httpRequest.Content = new StringContent(
            JsonSerializer.Serialize(payload, AssistantFormatting.WebJson),
            Encoding.UTF8,
            "application/json");

        using var doc = await SendAndReadBoundedJsonAsync(httpRequest, cancellationToken);
        if (doc is null)
        {
            return null;
        }

        if (doc.RootElement.TryGetProperty("message", out var message) &&
            message.TryGetProperty("content", out var content) &&
            content.ValueKind == JsonValueKind.String)
        {
            return content.GetString()?.Trim();
        }

        return null;
    }

    private async Task<JsonDocument?> SendAndReadBoundedJsonAsync(
        HttpRequestMessage httpRequest,
        CancellationToken cancellationToken)
    {
        using var response = await httpClient.SendAsync(
            httpRequest,
            HttpCompletionOption.ResponseHeadersRead,
            cancellationToken);

        if (!response.IsSuccessStatusCode)
        {
            return null;
        }

        if (response.Content.Headers.ContentLength is > MaxResponseBytes)
        {
            return null;
        }

        await using var stream = await response.Content.ReadAsStreamAsync(cancellationToken);
        using var buffer = new MemoryStream();
        var chunk = new byte[16 * 1024];
        var totalRead = 0;

        while (true)
        {
            var read = await stream.ReadAsync(chunk, cancellationToken);
            if (read == 0)
            {
                break;
            }

            totalRead += read;
            if (totalRead > MaxResponseBytes)
            {
                return null;
            }

            buffer.Write(chunk, 0, read);
        }

        buffer.Position = 0;
        return await JsonDocument.ParseAsync(buffer, cancellationToken: cancellationToken);
    }

    private static HttpRequestMessage CreateRequest(string provider, string endpointUrl)
    {
        var uri = new Uri(endpointUrl, UriKind.Absolute);
        var request = new HttpRequestMessage(HttpMethod.Post, uri);
        var allowLocal = ExternalAiNetworkGuard.ShouldAllowLocalNetwork(provider, uri);
        request.Options.Set(ExternalAiNetworkGuard.AllowLocalNetworkOptionKey, allowLocal);
        return request;
    }

    private static bool TryResolveValidatedBaseUrl(
        string provider,
        string? configuredBaseUrl,
        string? defaultBaseUrl,
        out string validatedBaseUrl)
    {
        validatedBaseUrl = string.Empty;
        var candidate = string.IsNullOrWhiteSpace(configuredBaseUrl)
            ? defaultBaseUrl
            : configuredBaseUrl.Trim();
        if (string.IsNullOrWhiteSpace(candidate))
        {
            return false;
        }

        if (!AssistantService.TryValidateProviderBaseUrl(provider, candidate, out var verified, out _) ||
            string.IsNullOrWhiteSpace(verified))
        {
            return false;
        }

        validatedBaseUrl = verified;
        return true;
    }

    private static bool TrySanitizeApiKey(string? rawApiKey, bool requireApiKey, out string? apiKey)
    {
        apiKey = null;
        if (string.IsNullOrWhiteSpace(rawApiKey))
        {
            return !requireApiKey;
        }

        if (!ExternalAiNetworkGuard.TryValidateApiKey(rawApiKey, out var sanitized, out _))
        {
            return false;
        }

        apiKey = sanitized;
        return true;
    }

    private static string BuildEndpointUrl(string rawBaseUrl, string suffixPath)
    {
        var trimmed = rawBaseUrl.Trim().TrimEnd('/');
        return trimmed.EndsWith(suffixPath, StringComparison.OrdinalIgnoreCase)
            ? trimmed
            : $"{trimmed}{suffixPath}";
    }
}
