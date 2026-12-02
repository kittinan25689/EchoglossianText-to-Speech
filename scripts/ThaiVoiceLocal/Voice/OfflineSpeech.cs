using System.Diagnostics;
using System.Text;
using NAudio.Wave;

namespace EchoglossianThaiVoice;

internal static class OfflineSpeech
{
    private static readonly SemaphoreSlim Gate = new(1);
    private static readonly string Runtime = Path.Combine(
        Path.GetDirectoryName(typeof(OfflineSpeech).Assembly.Location)!, "ThaiVoicePython");
    internal static bool Available => File.Exists(Path.Combine(Runtime, "python.exe")) &&
        File.Exists(Path.Combine(Runtime, "worker.py"));

    internal static async Task SpeakAsync(string text, SpeechOptions options, CancellationToken token)
    {
        if (!Available) throw new InvalidOperationException("Offline female voice runtime is missing. Reinstall the plugin.");
        if (text.Length > 2000) throw new InvalidOperationException("Dialogue is too long for offline speech.");
        await Gate.WaitAsync(token).ConfigureAwait(false);
        try
        {
            token.ThrowIfCancellationRequested();
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(60));
            var ct = timeout.Token;
            var info = new ProcessStartInfo
            {
                FileName = Path.Combine(Runtime, "python.exe"),
                WorkingDirectory = Runtime,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardInputEncoding = new UTF8Encoding(false),
            };
            info.ArgumentList.Add(Path.Combine(Runtime, "worker.py"));
            info.Environment["HF_HUB_OFFLINE"] = "1";
            info.Environment["HF_HUB_DISABLE_TELEMETRY"] = "1";
            info.Environment["PYTHONDONTWRITEBYTECODE"] = "1";
            using var process = Process.Start(info) ?? throw new InvalidOperationException("Could not start offline voice.");
            using var stop = ct.Register(() =>
            {
                try { if (!process.HasExited) process.Kill(entireProcessTree: true); } catch { }
            });
            try
            {
                var errorTask = process.StandardError.ReadToEndAsync(ct);
                using var wav = new MemoryStream();
                var outputTask = process.StandardOutput.BaseStream.CopyToAsync(wav, ct);
                var payload = global::System.Text.Json.JsonSerializer.Serialize(new { text, speed = 1.0 + options.Rate * 0.1 });
                await process.StandardInput.WriteAsync(payload.AsMemory(), ct).ConfigureAwait(false);
                process.StandardInput.Close();
                await Task.WhenAll(outputTask, errorTask, process.WaitForExitAsync(ct)).ConfigureAwait(false);
                ct.ThrowIfCancellationRequested();
                if (process.ExitCode != 0 || wav.Length < 44 || wav.Length > 9_000_000)
                    throw new InvalidOperationException("Offline female synthesis failed. Reinstall plugin or try a shorter line.");
                wav.Position = 0;
                using var reader = new WaveFileReader(wav);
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
            catch (OperationCanceledException) when (!token.IsCancellationRequested)
            {
                throw new InvalidOperationException("Offline voice generation timed out.");
            }
            finally
            {
                try { if (!process.HasExited) process.Kill(entireProcessTree: true); } catch { }
            }
        }
        finally { Gate.Release(); }
    }
}
