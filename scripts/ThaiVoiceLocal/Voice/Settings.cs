using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace EchoglossianThaiVoice;

public sealed class Settings
{
    public int Version { get; set; } = 1;
    public bool Enabled { get; set; }
    public string Engine { get; set; } = "OfflineFemale";
    public string Region { get; set; } = "southeastasia";
    public string ProtectedKey { get; set; } = "";
    public string AzureVoice { get; set; } = "th-TH-PremwadeeNeural";
    public string WindowsVoice { get; set; } = "";
    public int Volume { get; set; } = 80;
    public int Rate { get; set; }
    internal string GetKey()
    {
        if (string.IsNullOrEmpty(ProtectedKey))
            return Environment.GetEnvironmentVariable("THAITTT_AZURE_KEY") ?? "";
        try {
            var plaintext = WindowsCredentials.Unprotect(Convert.FromBase64String(ProtectedKey));
            try { return Encoding.UTF8.GetString(plaintext); }
            finally { CryptographicOperations.ZeroMemory(plaintext); }
        }
        catch (CryptographicException) { return ""; }
        catch (FormatException) { return ""; }
    }

    internal void SetKey(string key)
    {
        if (string.IsNullOrWhiteSpace(key)) { ProtectedKey = ""; return; }
        var plaintext = Encoding.UTF8.GetBytes(key.Trim());
        try { ProtectedKey = Convert.ToBase64String(WindowsCredentials.Protect(plaintext)); }
        finally { CryptographicOperations.ZeroMemory(plaintext); }
    }

    internal SpeechOptions Snapshot() => new(Engine, Region.Trim().ToLowerInvariant(), Engine == "Azure" ? GetKey() : "",
        Engine == "Windows" ? WindowsVoice : AzureVoice, Math.Clamp(Volume, 0, 100), Math.Clamp(Rate, -5, 5));
}

internal sealed record SpeechOptions(string Engine, string Region, string Key, string Voice, int Volume, int Rate)
{
    public bool Ready => Engine is "Windows" or "OfflineFemale" || (!string.IsNullOrWhiteSpace(Key) && Regex.IsMatch(Region, "^[a-z0-9]+$"));
}
