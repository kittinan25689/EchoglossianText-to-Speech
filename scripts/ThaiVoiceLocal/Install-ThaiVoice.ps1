param([switch]$CI, [switch]$Rebuild, [string]$ExportPackage)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$pin = 'a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$version = '4.2601.1128.2352'
$baseDir = Join-Path $env:LOCALAPPDATA 'EchoglossianThaiVoice'
$repository = Join-Path $baseDir 'repository'
$repoUrl = 'http://127.0.0.1:18765/pluginmaster.json'
$serverPort = 18765

function Start-LocalRepository {
    $manifest = Join-Path $repository 'pluginmaster.json'
    $package = Join-Path $repository 'latest.zip'
    if (-not (Test-Path $manifest) -or -not (Test-Path $package)) { throw 'Local repository is incomplete. Run with -Rebuild.' }
    $routes = @{
        '/pluginmaster.json' = @{ Path = $manifest; Type = 'application/json; charset=utf-8' }
        '/latest.zip' = @{ Path = $package; Type = 'application/zip' }
    }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $serverPort)
    try {
        $listener.Start()
        if (-not $CI) {
            Set-Clipboard -Value $repoUrl
            Write-Host ''
            Write-Host 'LOCAL DALAMUD REPOSITORY READY' -ForegroundColor Green
            Write-Host $repoUrl
            Write-Host 'URL copied to clipboard. Keep this window open while installing or updating.'
            Write-Host 'Disable stock Echoglossian and ThaiTextToTalk. Add URL in /xlsettings > Experimental > Custom Plugin Repositories. Search for Echoglossian Thai Voice.'
            Write-Host 'Press Ctrl+C to stop the local server.'
        }
        while ($true) {
            $client = $listener.AcceptTcpClient()
            try {
                $client.ReceiveTimeout = 3000
                $client.SendTimeout = 30000
                $stream = $client.GetStream()
                $request = New-Object System.Text.StringBuilder
                while ($request.Length -lt 8192) {
                    $b = $stream.ReadByte()
                    if ($b -lt 0) { break }
                    [void]$request.Append([char]$b)
                    if ($request.ToString().EndsWith("`r`n`r`n")) { break }
                }
                $first = $request.ToString().Split("`n")[0].Trim()
                $parts = $first.Split(' ')
                $route = if ($parts.Length -ge 2) { $parts[1].Split('?')[0] } else { '' }
                if ($parts.Length -eq 3 -and $parts[0] -in @('GET','HEAD') -and $routes.ContainsKey($route)) {
                    $file = $routes[$route]
                    $len = (Get-Item -LiteralPath $file.Path).Length
                    $header = "HTTP/1.1 200 OK`r`nContent-Type: $($file.Type)`r`nContent-Length: $len`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
                    $bytes = [Text.Encoding]::ASCII.GetBytes($header)
                    $stream.Write($bytes, 0, $bytes.Length)
                    if ($parts[0] -eq 'GET') {
                        $fs = [IO.File]::OpenRead($file.Path)
                        try { $fs.CopyTo($stream) } finally { $fs.Dispose() }
                    }
                } else {
                    $bytes = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found`r`nContent-Length: 0`r`nConnection: close`r`n`r`n")
                    $stream.Write($bytes, 0, $bytes.Length)
                }
            } catch { } finally { $client.Dispose() }
        }
    } finally { $listener.Stop() }
}

if (-not $CI -and -not $Rebuild -and (Test-Path (Join-Path $repository 'pluginmaster.json')) -and (Test-Path (Join-Path $repository 'latest.zip'))) {
    $existing = Get-Content -Raw (Join-Path $repository 'pluginmaster.json') | ConvertFrom-Json
    if (@($existing).Count -eq 1 -and $existing[0].AssemblyVersion -eq $version) {
        Start-LocalRepository
        exit
    }
}
$work = Join-Path $env:LOCALAPPDATA ('EchoglossianThaiVoice\build-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0,6)))
New-Item -ItemType Directory -Path $work -Force | Out-Null
$log = Join-Path $work 'build.log'
Start-Transcript -Path $log | Out-Null
try {
    Write-Host 'Echoglossian Thai Voice - local build only'
    Write-Host 'No modified upstream source or binary is uploaded.'
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
    if (-not $CI -and (-not $dotnet -or -not ((& dotnet --list-sdks | Out-String) -match '(?m)^10\.0\.'))) {
        $winget = Get-Command winget -ErrorAction SilentlyContinue
        if ($winget) {
            Write-Host 'Installing Microsoft .NET 10 SDK (Windows may request confirmation)...'
            & winget install --id Microsoft.DotNet.SDK.10 --exact --source winget --accept-package-agreements --accept-source-agreements
            $env:PATH = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
            $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
        }
    }
    if (-not $dotnet -or -not ((& dotnet --list-sdks | Out-String) -match '(?m)^10\.0\.')) {
        throw 'Install .NET 10 SDK x64 from https://dotnet.microsoft.com/download/dotnet/10.0 then run again.'
    }
    $archive = Join-Path $work 'source.zip'
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/lokinmodar/Echoglossian/archive/$pin.zip" -OutFile $archive
    Expand-Archive -LiteralPath $archive -DestinationPath $work
    $root = Join-Path $work "Echoglossian-$pin"
    if (-not (Test-Path (Join-Path $root 'Echoglossian.csproj'))) { throw 'Source archive not found.' }

    function Replace-One([string]$text, [string]$old, [string]$new) {
        $count = [regex]::Matches($text, [regex]::Escape($old)).Count
        if ($count -ne 1) { throw "Expected one source anchor, found $count : $old" }
        return $text.Replace($old, $new)
    }
    function Read-Source([string]$path) {
        return [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
    }
    function Patch-Handler([string]$surface) {
        $path = Join-Path $root "NativeUI/AddonHandlers/Talk/$( $surface )Handler.cs"
        $text = Read-Source $path
        $anchor = "      string translatedText)`n  {`n    var resolvedOverlayName"
        $inject = "      string translatedText)`n  {`n    global::EchoglossianThaiVoice.VoiceRuntime.Publish(`"$surface`", this.activeRequestId, originalText,`n        RuntimeLanguageHelper.GetConfiguredTargetLanguageCode(this.config.Lang), translatedText);`n    var resolvedOverlayName"
        $text = Replace-One $text $anchor $inject
        foreach ($pattern in @('(?m)^([ \t]*)this\.activeRequestId\+\+;', '(?m)^([ \t]*)this\.clearOverlay\(\);')) {
            if (-not [regex]::IsMatch($text, $pattern)) { throw "Missing lifecycle anchor: $surface" }
            $text = [regex]::Replace($text, $pattern, [System.Text.RegularExpressions.MatchEvaluator]{
                param($m)
                $m.Groups[1].Value + "global::EchoglossianThaiVoice.VoiceRuntime.Clear(`"$surface`");`n" + $m.Value
            })
        }
        [IO.File]::WriteAllText($path, $text, $utf8)
    }
    Patch-Handler 'Talk'
    Patch-Handler 'BattleTalk'
    # Expose speech settings directly in the main plugin configuration.
    $uiPath = Join-Path $root 'PluginUI/PluginConfigWindowRenderer.cs'
    $ui = Read-Source $uiPath
    $ui = Replace-One $ui '        this.DrawTranslationStatusHeader(context);' "        this.DrawTranslationStatusHeader(context);`n        global::EchoglossianThaiVoice.VoiceRuntime.DrawHeader();"
    $uiAnchor = '            if (ImGui.BeginTabItem(Resources.ConfigTab0Name))'
    $uiInsert = @'
            if (ImGui.BeginTabItem("Text-to-Speech"))
            {
                global::EchoglossianThaiVoice.VoiceRuntime.DrawInline();
                ImGui.EndTabItem();
            }

            if (ImGui.BeginTabItem(Resources.ConfigTab0Name))
'@
    $ui = Replace-One $ui $uiAnchor $uiInsert
    [IO.File]::WriteAllText($uiPath, $ui, $utf8)
    $path = Join-Path $root 'Echoglossian.cs'
    $text = Read-Source $path
    $text = Replace-One $text '    PluginInterface.UiBuilder.Draw += this.BuildUi;' "    PluginInterface.UiBuilder.Draw += this.BuildUi;`n    global::EchoglossianThaiVoice.VoiceRuntime.Initialize(PluginInterface, CommandManager);"
    $text = Replace-One $text '    this.startupAudit.Mark(PluginStartupStage.DisposeStarted);' "    global::EchoglossianThaiVoice.VoiceRuntime.Shutdown();`n    this.startupAudit.Mark(PluginStartupStage.DisposeStarted);"
    [IO.File]::WriteAllText($path, $text, $utf8)
    $path = Join-Path $root 'Echoglossian.csproj'
    $text = Read-Source $path
    $anchor = '<PackageReference Include="System.Drawing.Common" Version="10.0.10" />'
    $text = Replace-One $text $anchor ($anchor + "`n    " + '<PackageReference Include="System.Speech" Version="10.0.0" />' + "`n    " + '<PackageReference Include="NAudio" Version="2.2.1" />')
    [IO.File]::WriteAllText($path, $text, $utf8)
    # Preserve the original resource namespace but use a distinct assembly and plugin identity.
    $text = Read-Source $path
    $text = Replace-One $text '<AssemblyName>Echoglossian</AssemblyName>' '<AssemblyName>EchoglossianThaiVoice</AssemblyName><RootNamespace>Echoglossian</RootNamespace>'
    [IO.File]::WriteAllText($path, $text, $utf8)
    $originalManifest = Get-Content -LiteralPath (Join-Path $root 'Echoglossian.json') -Raw | ConvertFrom-Json
    $originalManifest.Name = 'Echoglossian Thai Voice'
    $originalManifest.InternalName = 'EchoglossianThaiVoice'
    $originalManifest.Description = 'Unofficial Echoglossian integration with Thai text-to-speech.'
    $originalManifest.Punchline = 'Thai dialogue translation and speech in one plugin.'
    $originalManifest.RepoUrl = 'https://github.com/kittinan25689/EchoglossianText-to-Speech'
    $originalManifest | Add-Member -NotePropertyName AssemblyVersion -NotePropertyValue $version -Force
    $originalManifest | Add-Member -NotePropertyName DalamudApiLevel -NotePropertyValue 15 -Force
    [IO.File]::WriteAllText((Join-Path $root 'EchoglossianThaiVoice.json'), ($originalManifest | ConvertTo-Json -Depth 20), $utf8)
    $voiceFiles = @{}
$voiceFiles['AzureSpeech.cs'] = @'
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
'@

$voiceFiles['WindowsSpeech.cs'] = @'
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
'@

$voiceFiles['WindowsCredentials.cs'] = @'
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

namespace EchoglossianThaiVoice;

// Windows DPAPI, current-user scope. No external managed dependency.
internal static class WindowsCredentials
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Blob { public int Size; public IntPtr Data; }
    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptProtectData(ref Blob input, string? description, IntPtr entropy,
        IntPtr reserved, IntPtr prompt, uint flags, out Blob output);
    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptUnprotectData(ref Blob input, IntPtr description, IntPtr entropy,
        IntPtr reserved, IntPtr prompt, uint flags, out Blob output);
    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr memory);

    internal static byte[] Protect(byte[] bytes) => Transform(bytes, true);
    internal static byte[] Unprotect(byte[] bytes) => Transform(bytes, false);

    private static byte[] Transform(byte[] bytes, bool protect)
    {
        var input = new Blob { Size = bytes.Length, Data = Marshal.AllocHGlobal(Math.Max(bytes.Length, 1)) };
        Blob output = default;
        try
        {
            Marshal.Copy(bytes, 0, input.Data, bytes.Length);
            const uint NoUi = 1;
            var ok = protect
                ? CryptProtectData(ref input, null, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, NoUi, out output)
                : CryptUnprotectData(ref input, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, NoUi, out output);
            if (!ok) throw new CryptographicException(new Win32Exception(Marshal.GetLastWin32Error()).Message);
            var result = new byte[output.Size];
            Marshal.Copy(output.Data, result, 0, result.Length);
            return result;
        }
        finally
        {
            for (int i = 0; i < input.Size; i++) Marshal.WriteByte(input.Data, i, 0);
            Marshal.FreeHGlobal(input.Data);
            if (output.Data != IntPtr.Zero)
            {
                for (int i = 0; i < output.Size; i++) Marshal.WriteByte(output.Data, i, 0);
                LocalFree(output.Data);
            }
        }
    }
}
'@

$voiceFiles['Settings.cs'] = @'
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
'@

$voiceFiles['Dialogue.cs'] = @'
namespace EchoglossianThaiVoice;

internal sealed record Dialogue(string Surface, string Speaker, string Original, string SourceLanguage);

internal static class ThaiText
{
    public static bool ContainsThai(string text) => text.Any(c => c is >= '\u0E01' and <= '\u0E5B');
}
'@

$voiceFiles['VoiceRuntime.cs'] = @'
using System.Text.Json;
using Dalamud.Bindings.ImGui;
using Dalamud.Game.Command;
using Dalamud.Interface.Windowing;
using Dalamud.Plugin;
using Dalamud.Plugin.Services;
using System.Numerics;

namespace EchoglossianThaiVoice;

// Independent TTS extension. Call only after the upstream handler has accepted
// a translated line. Never reads clipboard, game memory or translation database.
internal static class VoiceRuntime
{
    private static readonly object Gate = new();
    private static readonly AzureSpeech Azure = new();
    private static readonly Dictionary<string, (int Request, string Original, string Text)> Spoken = new();
    private static IDalamudPluginInterface? pi;
    private static ICommandManager? commands;
    private static WindowSystem? windows;
    private static VoiceWindow? window;
    private static Settings config = new();
    private static string configPath = "";
    private static string? playingSurface;
    private static CancellationTokenSource? active;
    private static Task? activeTask;
    private static bool started;
    private static bool commandRegistered;
    private static long receivedThai;
    private static long spokenLines;
    private static string lastSurface = "None";
    private static string lastTarget = "-";
    private static string initializationStatus = "Not initialized";
    private static volatile string status = "Ready";
    private const string Command = "/eglotts";

    internal static void Initialize(IDalamudPluginInterface pluginInterface, ICommandManager commandManager)
    {
        try
        {
            lock (Gate)
            {
                if (started) return;
                pi = pluginInterface;
                commands = commandManager;
                configPath = Path.Combine(pi.GetPluginConfigDirectory(), "ThaiVoice.settings.json");
                OfflineSpeech.Initialize(pluginInterface.AssemblyLocation.DirectoryName);
                try { if (File.Exists(configPath)) config = global::System.Text.Json.JsonSerializer.Deserialize<Settings>(File.ReadAllText(configPath)) ?? new(); }
                catch { config = new(); }
                windows = new WindowSystem("EchoglossianThaiVoice");
                window = new VoiceWindow();
                windows.AddWindow(window);
                pi.UiBuilder.Draw += windows.Draw;
                started = true;
                initializationStatus = "Initialized";
                try
                {
                    commandRegistered = commands.AddHandler(Command, new CommandInfo(OnCommand) { HelpMessage = "Open integrated Thai voice settings; on / off / test / stop" });
                    if (!commandRegistered) initializationStatus = "Initialized; /eglotts unavailable (command collision). Use Text-to-Speech tab.";
                }
                catch { initializationStatus = "Initialized; command registration failed. Use Text-to-Speech tab."; }
            }
        }
        catch (Exception ex) { initializationStatus = "TTS initialization failed: " + ex.GetType().Name; status = initializationStatus; }
    }

    internal static void Publish(string surface, int request, string original, string language, string translated)
    {
        // This is intentionally a no-throw boundary for the upstream UI.
        try
        {
            lock (Gate)
            {
                if (!started) return;
                lastSurface = surface;
                lastTarget = language;
                if ((!string.Equals(language, "th", StringComparison.OrdinalIgnoreCase) && !string.Equals(language, "th-TH", StringComparison.OrdinalIgnoreCase)) ||
                    string.IsNullOrWhiteSpace(translated) || !ThaiText.ContainsThai(translated)) return;
                receivedThai++;
                if (!config.Enabled || (playingSurface == "test" && activeTask is { IsCompleted: false })) return;
                var line = (request, original, translated);
                if (playingSurface == "Talk" && surface == "BattleTalk" && activeTask is { IsCompleted: false }) return;
                if (Spoken.TryGetValue(surface, out var previous) && previous == line) return;
                var options = config.Snapshot();
                if (!options.Ready) { status = "Configure Azure key and region."; return; }
                Spoken[surface] = line;
                spokenLines++;
                Start(surface, translated, options);
            }
        }
        catch { status = "Unable to start speech"; }
    }

    internal static void Clear(string surface)
    {
        try
        {
            lock (Gate)
            {
                Spoken.Remove(surface);
                if (playingSurface == surface) Cancel();
            }
        }
        catch { }
    }

    private static void Start(string surface, string text, SpeechOptions options)
    {
        Cancel();
        var cts = new CancellationTokenSource();
        active = cts;
        playingSurface = surface;
        status = "Speaking Thai";
        activeTask = Task.Run(async () =>
        {
            try
            {
                if (options.Engine == "OfflineFemale") await OfflineSpeech.SpeakAsync(text, options, cts.Token);
                else if (options.Engine == "Windows") await WindowsSpeech.SpeakAsync(text, options, cts.Token);
                else await Azure.SpeakAsync(text, options, cts.Token);
                if (!cts.IsCancellationRequested) status = "Ready";
            }
            catch (OperationCanceledException) when (cts.IsCancellationRequested) { }
            catch (Exception ex)
            {
                if (!cts.IsCancellationRequested)
                    status = ex is InvalidOperationException ? ex.Message : "Speech failed: " + ex.GetType().Name;
            }
        });
    }

    private static void Cancel()
    {
        var cts = active;
        var task = activeTask;
        active = null;
        activeTask = null;
        playingSurface = null;
        if (cts is null) return;
        cts.Cancel();
        if (task is null) cts.Dispose();
        else _ = task.ContinueWith(_ => cts.Dispose(), TaskScheduler.Default);
    }

    private static void Save()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(configPath)!);
            var temp = configPath + ".tmp";
            File.WriteAllText(temp, global::System.Text.Json.JsonSerializer.Serialize(config, new global::System.Text.Json.JsonSerializerOptions { WriteIndented = true }));
            File.Move(temp, configPath, true);
        }
        catch { status = "Unable to save voice settings."; }
    }

    private static void Enable(bool value)
    {
        config.Enabled = value;
        if (!value) Cancel();
        Spoken.Clear();
        Save();
    }

    private static void Test()
    {
        var options = config.Snapshot();
        if (!options.Ready) { status = "Configure Azure key and region."; return; }
        Start("test", "สวัสดี นักรบแห่งแสง ยินดีต้อนรับสู่การผจญภัยครั้งใหม่", options);
    }

    private static void OnCommand(string command, string args)
    {
        lock (Gate)
        {
            switch (args.Trim().ToLowerInvariant())
            {
                case "on": Enable(true); break;
                case "off": Enable(false); break;
                case "test": Test(); break;
                case "stop": Cancel(); break;
                default: if (window is not null) window.IsOpen = true; break;
            }
        }
    }

    internal static void Shutdown()
    {
        lock (Gate)
        {
            if (!started) return;
            started = false;
            Cancel();
            Spoken.Clear();
            if (pi is not null && windows is not null) pi.UiBuilder.Draw -= windows.Draw;
            if (commandRegistered) commands?.RemoveHandler(Command);
            commandRegistered = false;
            windows?.RemoveAllWindows();
            window = null;
            windows = null;
            commands = null;
            OfflineSpeech.Initialize(null);
            pi = null;
        }
    }

    internal static void DrawInline()
    {
        lock (Gate)
        {
            ImGui.TextWrapped("Integrated Thai Text-to-Speech");
            ImGui.TextWrapped("Runtime: " + initializationStatus);
            if (started && window is not null) window.DrawControls();
            else ImGui.TextWrapped("Speech is not initialized. Reload the plugin and check dalamud.log.");
        }
    }

    internal static void DrawHeader()
    {
        lock (Gate)
        {
            ImGui.SameLine();
            if (ImGui.Button("Thai Voice Settings") && window is not null) window.IsOpen = true;
            ImGui.SameLine();
            ImGui.TextDisabled(started ? (config.Enabled ? "TTS ON" : "TTS OFF") : "TTS not initialized");
        }
    }

    private sealed class VoiceWindow : Window
    {
        private string key = "";
        private string[] voices = [];
        private string localStatus = "Detect Thai voices first.";
        internal VoiceWindow() : base("Echoglossian - Thai Voice###EgloThaiVoice")
        {
            Size = new Vector2(580, 470);
            SizeCondition = ImGuiCond.FirstUseEver;
        }

        public override void Draw()
        {
            lock (Gate) DrawControls();
        }

        internal void DrawControls()
        {
            ImGui.PushID("ThaiVoiceControls");
            try
            {
                ImGui.TextWrapped("Speak Thai translations directly from Echoglossian. Talk and BattleTalk. No clipboard or database polling.");
                ImGui.TextWrapped("Enable the option below, select a Thai voice, and press Test Thai voice.");
                ImGui.Separator();
                var enabled = config.Enabled;
                if (ImGui.Checkbox("Enable Thai speech", ref enabled)) Enable(enabled);
                if (ImGui.RadioButton("Thai female - MakHam Paradee (offline, no key)", config.Engine == "OfflineFemale")) { config.Engine = "OfflineFemale"; Cancel(); Save(); }
                if (ImGui.RadioButton("Windows (offline)", config.Engine == "Windows")) { config.Engine = "Windows"; Cancel(); Save(); }
                if (ImGui.RadioButton("Azure (online)", config.Engine == "Azure")) { config.Engine = "Azure"; Cancel(); Save(); }
                if (config.Engine == "OfflineFemale")
                {
                    ImGui.TextWrapped(OfflineSpeech.Available ? "MakHamTTS Paradee: female Thai neural voice. Model and runtime bundled. No Internet or API key required for speech." : OfflineSpeech.Diagnostic);
                    ImGui.TextWrapped("This is a different voice from Microsoft Premwadee. First synthesis may take a moment.");
                }
                else if (config.Engine == "Windows")
                {
                    if (ImGui.Button("Detect Thai voices"))
                    {
                        try { voices = WindowsSpeech.Voices(); localStatus = voices.Length == 0 ? "No Thai SAPI voice installed. Use Azure or install one." : $"Found {voices.Length} Thai voice(s)."; }
                        catch { localStatus = "Could not detect voices."; }
                    }
                    ImGui.TextWrapped(localStatus);
                    if (ImGui.BeginCombo("Voice", string.IsNullOrEmpty(config.WindowsVoice) ? "Automatic" : config.WindowsVoice))
                    {
                        if (ImGui.Selectable("Automatic")) { config.WindowsVoice = ""; Save(); }
                        foreach (var voice in voices)
                            if (ImGui.Selectable(voice, config.WindowsVoice == voice)) { config.WindowsVoice = voice; Save(); }
                        ImGui.EndCombo();
                    }
                }
                else
                {
                    var region = config.Region;
                    if (ImGui.InputText("Azure region", ref region, 80)) config.Region = region;
                    ImGui.InputText("New API key", ref key, 512, ImGuiInputTextFlags.Password);
                    if (ImGui.Button("Save Azure credentials"))
                    {
                        try { if (!string.IsNullOrWhiteSpace(key)) config.SetKey(key); key = ""; Save(); }
                        catch { status = "Could not encrypt key."; }
                    }
                    ImGui.SameLine();
                    if (ImGui.Button("Clear saved key")) { config.ProtectedKey = ""; Save(); }
                    if (ImGui.BeginCombo("Voice", config.AzureVoice))
                    {
                        foreach (var voice in new[] { "th-TH-PremwadeeNeural", "th-TH-NiwatNeural", "th-TH-AcharaNeural" })
                            if (ImGui.Selectable(voice, config.AzureVoice == voice)) { config.AzureVoice = voice; Save(); }
                        ImGui.EndCombo();
                    }
                    ImGui.TextWrapped("Azure receives translated dialogue and may charge for synthesis. Key is encrypted locally.");
                }
                var volume = config.Volume;
                if (ImGui.SliderInt("Volume", ref volume, 0, 100)) { config.Volume = volume; Save(); }
                var rate = config.Rate;
                if (ImGui.SliderInt("Speed", ref rate, -5, 5)) { config.Rate = rate; Save(); }
                if (ImGui.Button("Test Thai voice")) Test();
                ImGui.SameLine();
                if (ImGui.Button("Stop")) Cancel();
                ImGui.TextWrapped("Status: " + status);
                ImGui.Separator();
                ImGui.TextWrapped($"Thai translation events received: {receivedThai} | Dialogue speech requests: {spokenLines}");
                ImGui.TextWrapped($"Last dialogue surface: {lastSurface} | Target: {lastTarget}");
                ImGui.TextWrapped("If events remain zero, enable Thai translation and Talk / BattleTalk in Echoglossian. If events increase but no audio, test your voice engine above.");
            }
            finally { ImGui.PopID(); }
        }
    }
}
'@

$voiceFiles['OfflineSpeech.cs'] = @'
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
'@

    $voiceDir = Join-Path $root 'ThaiVoice'
    New-Item -ItemType Directory -Path $voiceDir | Out-Null
    foreach ($name in $voiceFiles.Keys) {
        [IO.File]::WriteAllText((Join-Path $voiceDir $name), $voiceFiles[$name], $utf8)
    }

    $dalamud = Join-Path $env:APPDATA 'XIVLauncher\addon\Hooks\dev'
    if ($env:DALAMUD_HOME -and (Test-Path (Join-Path $env:DALAMUD_HOME 'Dalamud.dll'))) { $dalamud = $env:DALAMUD_HOME }
    if (-not (Test-Path (Join-Path $dalamud 'Dalamud.dll'))) {
        $dz = Join-Path $work 'dalamud.zip'
        $dd = Join-Path $work 'dalamud'
        Invoke-WebRequest -UseBasicParsing -Uri 'https://goatcorp.github.io/dalamud-distrib/latest.zip' -OutFile $dz
        Expand-Archive -LiteralPath $dz -DestinationPath $dd
        $dll = Get-ChildItem -LiteralPath $dd -Recurse -File -Filter 'Dalamud.dll' | Select-Object -First 1
        if (-not $dll) { throw 'Dalamud development assemblies not found.' }
        $dalamud = $dll.DirectoryName
    }
    $env:DALAMUD_HOME = $dalamud
    $output = Join-Path $work 'plugin'
    Push-Location $root
    try {
        & dotnet build Echoglossian.csproj -c Release -o $output '-p:RestoreLockedMode=false' '-p:IsPlogonBuild=True' '-p:Use_DalamudPackager=false' "-p:Version=$version"
        if ($LASTEXITCODE -ne 0) { throw "Build failed: $LASTEXITCODE" }
    } finally { Pop-Location }
    $plugin = Join-Path $output 'EchoglossianThaiVoice.dll'
    if (-not (Test-Path $plugin)) { throw 'Renamed plugin DLL missing from build output.' }
    $actualVersion = [Reflection.AssemblyName]::GetAssemblyName($plugin).Version.ToString()
    if ($actualVersion -ne $version) { throw "Unexpected assembly version: $actualVersion" }
    foreach ($dep in @('System.Speech.dll','NAudio.Core.dll','NAudio.WinMM.dll','e_sqlite3.dll')) {
        if (-not (Get-ChildItem -LiteralPath $output -Recurse -File -Filter $dep | Select-Object -First 1)) { throw "Missing $dep" }
    }
    if (-not (Test-Path (Join-Path $output 'Font/NotoSansThai-Medium.ttf'))) { throw 'Thai font missing.' }
    [IO.File]::WriteAllText((Join-Path $output 'EchoglossianThaiVoice.json'), ($originalManifest | ConvertTo-Json -Depth 20), $utf8)
    Copy-Item -LiteralPath (Join-Path $root 'LICENSE.txt') -Destination (Join-Path $output 'LICENSE.txt')
    $notice = @'
Echoglossian Thai Voice — unofficial modified build.
Upstream: lokinmodar/Echoglossian
Source revision: a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1
https://github.com/lokinmodar/Echoglossian/tree/a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1
Copyright and upstream contributors retained in the manifest and original source.
Changes: added Thai speech settings, Windows/Azure/Offline MakHam Paradee speech, dialogue lifecycle hooks,
distinct assembly/plugin identity, and local/CI packaging.
Offline model: PyThaiTTS 1.0.0 / MakHamTTS Paradee, PyThaiNLP (https://github.com/PyThaiNLP/PyThaiTTS; https://huggingface.co/pythainlp/MakHamTTS). Python and wheel license metadata included in ThaiVoicePython.
Integration source and build recipe:
https://github.com/kittinan25689/EchoglossianText-to-Speech/tree/thai-voice-local/scripts/ThaiVoiceLocal
Upstream LICENSE.txt states CC BY 4.0; source file headers and project metadata
state CC BY-NC-ND 4.0. These notices conflict and have not been clarified by the
rights holder. No change to upstream licensing or claim of endorsement is made.
'@
    [IO.File]::WriteAllText((Join-Path $output 'UPSTREAM-NOTICE.txt'), $notice, $utf8)
    # Do not include an old-identity manifest or build-generated zip.
    $oldManifest = Join-Path $output 'Echoglossian.json'
    if (Test-Path $oldManifest) { Remove-Item -LiteralPath $oldManifest }
    # Bundle a private x64 Python runtime and installed wheels; do not install Python for players.
    $pythonDir = Join-Path $output 'ThaiVoicePython'
    $pythonZip = Join-Path $work 'python-embed.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip' -OutFile $pythonZip
    if ((Get-FileHash -LiteralPath $pythonZip -Algorithm MD5).Hash.ToLowerInvariant() -ne 'fe8ef205f2e9c3ba44d0cf9954e1abd3') { throw 'Python runtime checksum mismatch.' }
    Expand-Archive -LiteralPath $pythonZip -DestinationPath $pythonDir
    $site = Join-Path $pythonDir 'Lib/site-packages'
    New-Item -ItemType Directory -Path $site -Force | Out-Null
    $builderPython = Get-Command python -ErrorAction SilentlyContinue
    if (-not $builderPython) { throw 'Building locally requires Python 3.12 x64. The published plugin bundles Python.' }
    & python -c "import sys,struct; assert sys.version_info[:2]==(3,12) and struct.calcsize('P')==8"
    if ($LASTEXITCODE -ne 0) { throw 'Build requires Python 3.12 x64.' }
    & python -m pip install --disable-pip-version-check --only-binary=:all: --no-compile --target $site 'pythaitts==1.0.0'
    if ($LASTEXITCODE -ne 0) { throw 'Offline voice dependencies failed to install.' }
    [IO.File]::WriteAllLines((Join-Path $pythonDir 'python312._pth'), @('python312.zip', '.', 'Lib\site-packages', 'import site'), $utf8)
    $worker = @'
"""Offline Thai female speech worker; stdin JSON, stdout PCM WAV, no network."""
import contextlib
import io
import json
import os
import socket
import sys
import wave

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

def no_network(*args, **kwargs):
    raise RuntimeError("Offline voice: network disabled")

socket.socket.connect = no_network
socket.socket.connect_ex = no_network
socket.create_connection = no_network
socket.getaddrinfo = no_network

def synthesize(text, speed):
    import numpy as np
    from pythaitts import TTS
    tts = TTS(pretrained="makham_paradee", intra_op_threads=2)
    chunks = []
    # The documented stream API splits text at the model phoneme limit.
    for chunk in tts.stream(text, return_type="waveform", max_phonemes=350, speed=speed):
        audio = np.asarray(chunk, dtype=np.float32).reshape(-1)
        if audio.size:
            chunks.append(audio)
    if not chunks:
        raise ValueError("No audio generated")
    audio = np.concatenate(chunks)
    if audio.size > 24_000 * 180 or not np.all(np.isfinite(audio)):
        raise ValueError("Invalid or oversized audio")
    pcm = (np.clip(audio, -1, 1) * 32767).astype("<i2")
    result = io.BytesIO()
    with wave.open(result, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(24000)
        wf.writeframes(pcm.tobytes())
    return result.getvalue()

def main():
    if "--self-test" in sys.argv:
        # Test the exact bundled worker, including Thai digits and English text.
        with contextlib.redirect_stdout(sys.stderr):
            wav = synthesize("สวัสดีค่ะ นักรบแห่งแสง ยินดีต้อนรับ มี 3 ภารกิจใน FFXIV", 1.0)
        with wave.open(io.BytesIO(wav), "rb") as wf:
            assert wf.getframerate() == 24000 and wf.getnframes() > 2400
        print("Offline Thai female voice smoke test passed:", len(wav), "bytes")
        return
    data = json.loads(sys.stdin.buffer.read(65536).decode("utf-8"))
    text = data["text"]
    speed = float(data["speed"])
    if not isinstance(text, str) or not 0 < len(text) <= 2000 or not 0.5 <= speed <= 1.5:
        raise ValueError("Invalid speech request")
    with contextlib.redirect_stdout(sys.stderr):
        wav = synthesize(text, speed)
    sys.stdout.buffer.write(wav)
    sys.stdout.buffer.flush()

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        # Never echo translated dialogue or request JSON to logs.
        print(type(e).__name__, file=sys.stderr)
        sys.exit(1)
'@
    [IO.File]::WriteAllText((Join-Path $pythonDir 'worker.py'), $worker, $utf8)
    $env:HF_HUB_OFFLINE = '1'
    $env:HF_HUB_DISABLE_TELEMETRY = '1'
    $env:TRANSFORMERS_OFFLINE = '1'
    & (Join-Path $pythonDir 'python.exe') (Join-Path $pythonDir 'worker.py') --self-test
    if ($LASTEXITCODE -ne 0) { throw 'Offline female voice synthesis test failed.' }
    Write-Host 'OFFLINE FEMALE VOICE VERIFIED'

    $stage = Join-Path $work 'repository'
    New-Item -ItemType Directory -Path $stage | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = Join-Path $stage 'latest.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($output, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
    $archiveCheck = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($required in @('EchoglossianThaiVoice.dll','EchoglossianThaiVoice.json','Font/NotoSansThai-Medium.ttf','ThaiVoicePython/python.exe','ThaiVoicePython/worker.py')) {
            if (-not ($archiveCheck.Entries | Where-Object { $_.FullName.Replace('\','/') -eq $required })) { throw "Package missing $required" }
        }
    } finally { $archiveCheck.Dispose() }
    $originalManifest | Add-Member -NotePropertyName DownloadLinkInstall -NotePropertyValue 'http://127.0.0.1:18765/latest.zip' -Force
    $originalManifest | Add-Member -NotePropertyName DownloadLinkUpdate -NotePropertyValue 'http://127.0.0.1:18765/latest.zip' -Force
    $originalManifest | Add-Member -NotePropertyName DownloadLinkTesting -NotePropertyValue 'http://127.0.0.1:18765/latest.zip' -Force
    $originalManifest | Add-Member -NotePropertyName TestingAssemblyVersion -NotePropertyValue $version -Force
    $originalManifest | Add-Member -NotePropertyName LastUpdated -NotePropertyValue ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Force
    $originalManifest | Add-Member -NotePropertyName AcceptsFeedback -NotePropertyValue $false -Force
    [IO.File]::WriteAllText((Join-Path $stage 'pluginmaster.json'), (ConvertTo-Json -InputObject @($originalManifest) -Depth 20), $utf8)
    $validated = Get-Content -Raw (Join-Path $stage 'pluginmaster.json') | ConvertFrom-Json
    if (@($validated).Count -ne 1 -or $validated[0].InternalName -ne 'EchoglossianThaiVoice') { throw 'Repository manifest verification failed.' }
    if ($ExportPackage) {
        if (-not $CI) { throw 'ExportPackage is reserved for CI.' }
        $target = [IO.Path]::GetFullPath($ExportPackage)
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        Copy-Item -LiteralPath $zip -Destination (Join-Path $target 'latest.zip') -Force
    }
    Write-Host 'BUILD AND LOCAL PACKAGE PASSED' -ForegroundColor Green
    Write-Host $plugin
    if (-not $CI) {
        if (Test-Path $repository) {
            $backup = Join-Path $baseDir ('repository-backup-' + [guid]::NewGuid().ToString('N'))
            Move-Item -LiteralPath $repository -Destination $backup
            try { Move-Item -LiteralPath $stage -Destination $repository }
            catch { Move-Item -LiteralPath $backup -Destination $repository; throw }
        } else { Move-Item -LiteralPath $stage -Destination $repository }
        Start-LocalRepository
    }
} catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Build log: $log"
    throw
} finally { Stop-Transcript | Out-Null }
