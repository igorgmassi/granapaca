using System.Text.Json;
using System.Text.Json.Serialization;

namespace GranaPaCa.Api;

/// <summary>
/// Rejects NUL (\u0000) characters in JSON string payloads before they reach PostgreSQL/Npgsql (SQLSTATE 22021).
/// </summary>
internal sealed class RejectNullCharStringJsonConverter : JsonConverter<string>
{
    public override string? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType == JsonTokenType.Null)
        {
            return null;
        }

        if (reader.TokenType != JsonTokenType.String)
        {
            throw new JsonException("Esperado valor textual JSON.");
        }

        var value = reader.GetString();
        if (value is not null && value.Contains('\0', StringComparison.Ordinal))
        {
            throw new JsonException("A entrada contém caractere nulo (\\u0000) inválido.");
        }

        return value;
    }

    public override void Write(Utf8JsonWriter writer, string value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value);

    public override string ReadAsPropertyName(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var value = reader.GetString() ?? string.Empty;
        if (value.Contains('\0', StringComparison.Ordinal))
        {
            throw new JsonException("A entrada contém caractere nulo (\\u0000) inválido.");
        }

        return value;
    }

    public override void WriteAsPropertyName(Utf8JsonWriter writer, string value, JsonSerializerOptions options) =>
        writer.WritePropertyName(value);
}
