using System.Speech.Synthesis;

namespace EchoglossianThaiVoice;

internal static class WindowsSpeech
{
    private static readonly SemaphoreSlim Gate = new(1);
    public static string[] Voices()
    {
        using var synth = new SpeechSynthesizer();
        return synth.GetInstalledVoices().Where(v => v.Enabled && v.VoiceInfo.Culture.TwoLetterISOLanguageName == "th")
            .Select(v => v.VoiceInfo.Name).ToArray();
    }

    public static async Task SpeakAsync(string text, SpeechOptions options, CancellationToken token)
    {
        await Gate.WaitAsync(token).ConfigureAwait(false);
        try
        {
            token.ThrowIfCancellationRequested();
            using var synth = new SpeechSynthesizer();
            var voices = synth.GetInstalledVoices().Where(v => v.Enabled && v.VoiceInfo.Culture.TwoLetterISOLanguageName == "th")
                .Select(v => v.VoiceInfo.Name).ToArray();
            if (voices.Length == 0) throw new InvalidOperationException("No Thai SAPI voice installed. Select Azure or install a compatible Thai Windows voice.");
            synth.SelectVoice(voices.Contains(options.Voice) ? options.Voice : voices[0]);
            synth.Volume = options.Volume;
            synth.Rate = options.Rate;
            synth.SetOutputToDefaultAudioDevice();
            var completion = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            synth.SpeakCompleted += (_, e) =>
            {
                if (e.Error != null) completion.TrySetException(e.Error);
                else if (e.Cancelled) completion.TrySetCanceled();
                else completion.TrySetResult(true);
            };
            synth.SpeakAsync(text);
            using var registration = token.Register(() => { try { synth.SpeakAsyncCancelAll(); } catch { } });
            await completion.Task.WaitAsync(token).ConfigureAwait(false);
        }
        finally { Gate.Release(); }
    }
}
