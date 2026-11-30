using System.Security.Cryptography;
using System.Text;
using GranaPaCa.Modules.Keyring.Contracts;

namespace GranaPaCa.Modules.Keyring;

internal sealed class MasterKeyedHashService(MasterKeyRing masterKeyRing) : IKeyedHashService
{
    private const int DerivedKeyLengthBytes = 32;
    private const string Prefix = "hmac-sha256:v1:";

    public string ComputeHash(string purpose, ReadOnlySpan<byte> data)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(purpose);
        var keyId = masterKeyRing.PrimaryKeyId;
        var masterKey = masterKeyRing.GetKey(keyId);
        return ComputeForKey(keyId, masterKey, purpose, data);
    }

    public IReadOnlyList<string> ComputeCandidateHashes(string purpose, ReadOnlySpan<byte> data)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(purpose);
        var allKeys = masterKeyRing.GetAllKeys();
        var results = new string[allKeys.Count];
        for (var i = 0; i < allKeys.Count; i++)
        {
            results[i] = ComputeForKey(allKeys[i].Key, allKeys[i].Value, purpose, data);
        }

        return results;
    }

    private static string ComputeForKey(
        string keyId,
        byte[] masterKey,
        string purpose,
        ReadOnlySpan<byte> data)
    {
        var info = Encoding.UTF8.GetBytes($"granapaca:keyed-hash:v1:{purpose}");
        Span<byte> derivedKey = stackalloc byte[DerivedKeyLengthBytes];
        Span<byte> mac = stackalloc byte[32];
        try
        {
            HKDF.DeriveKey(HashAlgorithmName.SHA256, masterKey, derivedKey, ReadOnlySpan<byte>.Empty, info);
            HMACSHA256.HashData(derivedKey, data, mac);
            return $"{Prefix}{keyId}:{Convert.ToHexStringLower(mac)}";
        }
        finally
        {
            CryptographicOperations.ZeroMemory(derivedKey);
            CryptographicOperations.ZeroMemory(mac);
        }
    }
}
