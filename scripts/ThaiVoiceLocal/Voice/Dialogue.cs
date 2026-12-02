namespace EchoglossianThaiVoice;

internal sealed record Dialogue(string Surface, string Speaker, string Original, string SourceLanguage);

internal static class ThaiText
{
    public static bool ContainsThai(string text) => text.Any(c => c is >= '\u0E01' and <= '\u0E5B');
}
