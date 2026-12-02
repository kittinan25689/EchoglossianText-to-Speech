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
