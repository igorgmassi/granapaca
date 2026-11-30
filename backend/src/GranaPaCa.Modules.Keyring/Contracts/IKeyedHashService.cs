namespace GranaPaCa.Modules.Keyring.Contracts;

/// <summary>
/// Computes domain-separated keyed HMAC-SHA256 digests derived from the external master key ring.
/// </summary>
public interface IKeyedHashService
{
    string ComputeHash(string purpose, ReadOnlySpan<byte> data);

    IReadOnlyList<string> ComputeCandidateHashes(string purpose, ReadOnlySpan<byte> data);
}
