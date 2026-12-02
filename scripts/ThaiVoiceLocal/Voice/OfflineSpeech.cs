using System.Diagnostics;
using System.Text;
using NAudio.Wave;

namespace EchoglossianThaiVoice;

internal static class OfflineSpeech
{
    private static readonly SemaphoreSlim Gate = new(1);
    // Dalamud loads plugin assemblies from memory; Assembly.Location can be empty.
    // Obtain the actual DLL directory from IDalamudPluginInterface.AssemblyLocation.
    private static volatile string? runtimeDirectory;
    internal static void Initialize(string? pluginDirectory)
    {
        runtimeDirectory = null;
        if (!string.IsNullOrWhiteSpace(pluginDirectory) && Path.IsPathFullyQualified(pluginDirectory))
            runtimeDirectory = Path.Combine(pluginDirectory, "ThaiVoicePython");
    }

    private static bool IsAvailable(string? directory) =>
        !string.IsNullOrWhiteSpace(directory) &&
        File.Exists(Path.Combine(directory, "python.exe")) &&
        File.Exists(Path.Combine(directory, "worker.py"));

    internal static bool Available => IsAvailable(runtimeDirectory);
    internal static string Diagnostic => runtimeDirectory is null
        ? "Offline voice directory not initialized. Reload the plugin."
        : Available ? "Offline voice runtime found."
        : "Offline voice files missing from the plugin folder. Reinstall the latest package.";

    internal static async Task SpeakAsync(string text, SpeechOptions options, CancellationToken token)
    {
        var runtime = runtimeDirectory;
        if (runtime is null || !IsAvailable(runtime))
            throw new InvalidOperationException(Diagnostic);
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
                FileName = Path.Combine(runtime, "python.exe"),
                WorkingDirectory = runtime,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardInputEncoding = new UTF8Encoding(false),
            };
            info.ArgumentList.Add(Path.Combine(runtime, "worker.py"));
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
