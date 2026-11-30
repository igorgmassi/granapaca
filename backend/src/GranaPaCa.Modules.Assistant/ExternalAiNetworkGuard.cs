using System.Net;
using System.Net.Sockets;

namespace GranaPaCa.Modules.Assistant;

/// <summary>
/// Outbound SSRF, DNS-rebinding, redirect, and header-injection guard for external AI provider calls.
/// </summary>
internal static class ExternalAiNetworkGuard
{
    internal const int MaxApiKeyLength = 512;
    internal const int MaxModelLength = 200;

    internal static readonly HttpRequestOptionsKey<bool> AllowLocalNetworkOptionKey =
        new("GranaPaCa.Assistant.AllowLocalNetwork");

    internal static readonly IReadOnlyDictionary<string, string> CloudProviderAllowedHosts =
        new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["google"] = "generativelanguage.googleapis.com",
            ["groq"] = "api.groq.com",
            ["openrouter"] = "openrouter.ai",
            ["openai"] = "api.openai.com",
            ["anthropic"] = "api.anthropic.com",
        };

    internal static SocketsHttpHandler CreateHttpMessageHandler(
        Func<string, CancellationToken, Task<IPAddress[]>>? dnsResolver = null)
    {
        var resolver = dnsResolver ?? Dns.GetHostAddressesAsync;
        return new SocketsHttpHandler
        {
            AllowAutoRedirect = false,
            PooledConnectionLifetime = TimeSpan.FromMinutes(2),
            ConnectCallback = (context, cancellationToken) =>
                ConnectValidatedAsync(context, resolver, cancellationToken),
        };
    }

    internal static async ValueTask<Stream> ConnectValidatedAsync(
        SocketsHttpConnectionContext context,
        Func<string, CancellationToken, Task<IPAddress[]>> dnsResolver,
        CancellationToken cancellationToken)
    {
        var rawHost = context.DnsEndPoint.Host;
        var host = rawHost.Trim().TrimEnd('.').ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(host) || IsBlockedMetadataHostname(host))
        {
            throw new HttpRequestException($"Outbound AI host '{rawHost}' is blocked by SSRF policy.");
        }

        var allowLocalNetwork =
            context.InitialRequestMessage.Options.TryGetValue(AllowLocalNetworkOptionKey, out var flag) && flag;

        IPAddress[] addresses;
        if (IPAddress.TryParse(host, out var literalIp))
        {
            addresses = [literalIp];
        }
        else
        {
            addresses = await dnsResolver(host, cancellationToken);
        }

        if (addresses.Length == 0)
        {
            throw new HttpRequestException($"Could not resolve any IP address for outbound AI host '{rawHost}'.");
        }

        // Validate EVERY resolved IP before opening a socket to prevent DNS rebinding / mixed-record bypasses.
        foreach (var candidate in addresses)
        {
            if (!IsIpAllowed(candidate, allowLocalNetwork))
            {
                throw new HttpRequestException(
                    $"Outbound AI host '{rawHost}' resolved to a disallowed IP address.");
            }
        }

        Exception? lastException = null;
        foreach (var validatedIp in addresses)
        {
            var socket = new Socket(validatedIp.AddressFamily, SocketType.Stream, ProtocolType.Tcp)
            {
                NoDelay = true,
            };
            try
            {
                await socket.ConnectAsync(new IPEndPoint(validatedIp, context.DnsEndPoint.Port), cancellationToken);
                return new NetworkStream(socket, ownsSocket: true);
            }
            catch (Exception ex) when (ex is SocketException or OperationCanceledException)
            {
                socket.Dispose();
                if (cancellationToken.IsCancellationRequested)
                {
                    throw;
                }

                lastException = ex;
            }
        }

        throw new HttpRequestException(
            $"Failed to connect to validated outbound AI host '{rawHost}'.",
            lastException);
    }

    internal static bool IsBlockedMetadataHostname(string normalizedHost) =>
        normalizedHost is "metadata.google.internal" or "metadata" or "instance-data";

    internal static bool IsLocalHostname(string normalizedHost) =>
        normalizedHost is "localhost" or "ip6-localhost" or "ip6-loopback"
        || normalizedHost.EndsWith(".localhost", StringComparison.Ordinal)
        || normalizedHost.EndsWith(".local", StringComparison.Ordinal)
        || normalizedHost.EndsWith(".internal", StringComparison.Ordinal)
        || !normalizedHost.Contains('.');

    internal static bool IsIpAllowed(IPAddress ip, bool allowLocalNetwork)
    {
        var normalized = ip.IsIPv4MappedToIPv6 ? ip.MapToIPv4() : ip;

        if (IsAlwaysBlockedAddress(normalized))
        {
            return false;
        }

        if (!allowLocalNetwork && IsPrivateOrLoopbackOrSpecialPublicBlocked(normalized))
        {
            return false;
        }

        return true;
    }

    internal static bool IsAlwaysBlockedAddress(IPAddress ip)
    {
        var normalized = ip.IsIPv4MappedToIPv6 ? ip.MapToIPv4() : ip;

        if (normalized.Equals(IPAddress.Any) || normalized.Equals(IPAddress.IPv6Any))
        {
            return true;
        }

        if (normalized.AddressFamily == AddressFamily.InterNetwork)
        {
            var b = normalized.GetAddressBytes();
            return b[0] == 0                                         // 0.0.0.0/8 (unspecified)
                || (b[0] == 169 && b[1] == 254)                      // 169.254.0.0/16 (link-local / cloud metadata)
                || (b[0] == 198 && (b[1] == 18 || b[1] == 19))       // 198.18.0.0/15 (benchmarking)
                || b[0] >= 224;                                      // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved/broadcast
        }

        if (normalized.AddressFamily == AddressFamily.InterNetworkV6)
        {
            var b = normalized.GetAddressBytes();

            // fe80::/10 (link-local)
            if (b[0] == 0xFE && (b[1] & 0xC0) == 0x80)
            {
                return true;
            }

            // fec0::/10 (deprecated site-local)
            if (b[0] == 0xFE && (b[1] & 0xC0) == 0xC0)
            {
                return true;
            }

            // ff00::/8 (multicast)
            if (b[0] == 0xFF)
            {
                return true;
            }

            // 64:ff9b::/96 (NAT64 well-known) and 64:ff9b:1::/48 (NAT64 local-use)
            if (b[0] == 0x00 && b[1] == 0x64 && b[2] == 0xFF && b[3] == 0x9B)
            {
                var isWellKnown96 = b[4] == 0 && b[5] == 0 && b[6] == 0 && b[7] == 0 &&
                                    b[8] == 0 && b[9] == 0 && b[10] == 0 && b[11] == 0;
                var isLocalUse48 = b[4] == 0 && b[5] == 0x01;
                if (isWellKnown96 || isLocalUse48)
                {
                    return true;
                }
            }

            // 2001::/32 (Teredo)
            if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x00 && b[3] == 0x00)
            {
                return true;
            }

            // 2002::/16 (6to4)
            if (b[0] == 0x20 && b[1] == 0x02)
            {
                return true;
            }

            // 2001:db8::/32 (documentation)
            if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0D && b[3] == 0xB8)
            {
                return true;
            }

            // 100::/64 (discard-only)
            if (b[0] == 0x01 && b[1] == 0x00 && b[2] == 0 && b[3] == 0 &&
                b[4] == 0 && b[5] == 0 && b[6] == 0 && b[7] == 0)
            {
                return true;
            }
        }

        return false;
    }

    internal static bool IsPrivateOrLoopbackOrSpecialPublicBlocked(IPAddress ip)
    {
        var normalized = ip.IsIPv4MappedToIPv6 ? ip.MapToIPv4() : ip;

        if (IPAddress.IsLoopback(normalized))
        {
            return true;
        }

        if (normalized.AddressFamily == AddressFamily.InterNetwork)
        {
            var b = normalized.GetAddressBytes();
            return b[0] == 127
                || b[0] == 10
                || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
                || (b[0] == 192 && b[1] == 168)
                || (b[0] == 100 && b[1] >= 64 && b[1] <= 127)         // 100.64.0.0/10 (CGNAT)
                || (b[0] == 192 && b[1] == 0 && b[2] == 0)           // 192.0.0.0/24 (IETF protocol assignments)
                || (b[0] == 192 && b[1] == 0 && b[2] == 2)           // 192.0.2.0/24 (TEST-NET-1)
                || (b[0] == 198 && b[1] == 51 && b[2] == 100)        // 198.51.100.0/24 (TEST-NET-2)
                || (b[0] == 203 && b[1] == 0 && b[2] == 113);        // 203.0.113.0/24 (TEST-NET-3)
        }

        if (normalized.AddressFamily == AddressFamily.InterNetworkV6)
        {
            var b = normalized.GetAddressBytes();
            // fc00::/7 (Unique Local Addresses)
            return (b[0] & 0xFE) == 0xFC;
        }

        return false;
    }

    internal static bool ShouldAllowLocalNetwork(string provider, Uri endpointUri)
    {
        if (provider is not ("ollama" or "openai_compatible"))
        {
            return false;
        }

        var host = endpointUri.DnsSafeHost.Trim().TrimEnd('.').ToLowerInvariant();
        if (IPAddress.TryParse(host, out var ip))
        {
            return !IsAlwaysBlockedAddress(ip) && IsPrivateOrLoopbackOrSpecialPublicBlocked(ip);
        }

        return IsLocalHostname(host);
    }

    internal static bool TryValidateApiKey(string rawApiKey, out string sanitized, out string? error)
    {
        sanitized = string.Empty;
        error = null;

        var trimmed = rawApiKey.Trim();
        if (trimmed.Length == 0 || trimmed.Length > MaxApiKeyLength)
        {
            error = $"A chave de API deve ter entre 1 e {MaxApiKeyLength} caracteres.";
            return false;
        }

        // Printable ASCII without spaces or control characters (prevents header injection and FormatException).
        foreach (var ch in trimmed)
        {
            if (ch < 0x21 || ch > 0x7E)
            {
                error = "A chave de API deve conter apenas caracteres ASCII imprimíveis, sem espaços ou quebras de linha.";
                return false;
            }
        }

        sanitized = trimmed;
        return true;
    }

    internal static bool TryValidateModel(string? rawModel, out string sanitized, out string? error)
    {
        sanitized = string.Empty;
        error = null;

        if (string.IsNullOrWhiteSpace(rawModel))
        {
            return true;
        }

        var trimmed = rawModel.Trim();
        if (trimmed.Length > MaxModelLength)
        {
            error = $"O nome do modelo excede o limite de {MaxModelLength} caracteres.";
            return false;
        }

        foreach (var ch in trimmed)
        {
            if (char.IsControl(ch))
            {
                error = "O nome do modelo contém caracteres de controle inválidos.";
                return false;
            }
        }

        sanitized = trimmed;
        return true;
    }
}
