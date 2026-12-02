using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using NAudio.Wave;

namespace EchoglossianThaiVoice;

internal sealed class AzureSpeech
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };
    private static readonly SemaphoreSlim AudioGate = new(1);
    private static readonly XNamespace Ssml = "http://www.w3.org/2001/10/synthesis";
    private static readonly string[] Voices = ["th-TH-PremwadeeNeural", "th-TH-NiwatNeural", "th-TH-AcharaNeural"];
    

    public async Task SpeakAsync(string text, SpeechOptions options, CancellationToken token)
    {
        if (!ThaiText.ContainsThai(text)) return;
        if (!options.Ready) throw new InvalidOperationException("Configure Azure key and region.");
        var voice = options.Voice;
        if (!Voices.Contains(voice)) throw new ArgumentException("Unsupported voice.");
        var region = options.Region;
        var key = options.Key;
        var ssml = new XElement(Ssml + "speak", new XAttribute("version", "1.0"),
            new XAttribute(XNamespace.Xml + "lang", "th-TH"),
            new XElement(Ssml + "voice", new XAttribute("name", voice),
                new XElement(Ssml + "prosody", new XAttribute("rate", (options.Rate * 10).ToString(System.Globalization.CultureInfo.InvariantCulture) + "%"), text)));
        using var request = new HttpRequestMessage(HttpMethod.Post,
            $"https://{region}.tts.speech.microsoft.com/cognitiveservices/v1");
        request.Headers.Add("Ocp-Apim-Subscription-Key", key);
        request.Headers.Add("X-Microsoft-OutputFormat", "riff-24khz-16bit-mono-pcm");
        request.Headers.UserAgent.ParseAdd("ThaiTextToTalk/0.2");
        request.Content = new StringContent(ssml.ToString(SaveOptions.DisableFormatting), Encoding.UTF8, "application/ssml+xml");
        using var response = await Http.SendAsync(request, token).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException($"Azure Speech HTTP {(int)response.StatusCode}.");
        var wav = await response.Content.ReadAsByteArrayAsync(token).ConfigureAwait(false);
        await AudioGate.WaitAsync(token).ConfigureAwait(false);
        try
        {
            token.ThrowIfCancellationRequested();
            using var stream = new MemoryStream(wav, writable: false);
            using var reader = new WaveFileReader(stream);
            using var output = new WaveOutEvent();
            output.Init(reader);
            output.Volume = options.Volume / 100f;
            output.Play();
            try
            {
                while (output.PlaybackState == PlaybackState.Playing)
                    await Task.Delay(40, token).ConfigureAwait(false);
            }
            finally { output.Stop(); }
        }
        finally { AudioGate.Release(); }
    }
}
