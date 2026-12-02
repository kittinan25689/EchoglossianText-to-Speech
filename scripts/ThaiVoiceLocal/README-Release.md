# Echoglossian Thai Voice (unofficial)
Integrated Thai speech for Echoglossian, based on upstream v4-series at a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1. Original authors and contributors retained. See upstream LICENSE.txt and package UPSTREAM-NOTICE.txt. The root license and source headers are inconsistent; no claim of upstream approval is made.

## Dalamud API 15
After the first successful publish, add:
```
https://raw.githubusercontent.com/kittinan25689/EchoglossianText-to-Speech/refs/heads/thai-voice-local/pluginmaster.json
```
Disable original Echoglossian and ThaiTextToTalk first. In /xlsettings > Experimental > Custom Plugin Repositories add the URL. In /xlplugins install **Echoglossian Thai Voice**. Configure Thai translation again because the internal identity is distinct. Open the **Text-to-Speech** tab in the main Echoglossian configuration (or /eglotts), select Windows (requires compatible Thai SAPI voice) or Azure (requires credentials; sends accepted translations to Azure), test, enable speech. Keep Talk/BattleTalk enabled in the translation settings. The integration does not require clipboard copying. The tab shows received translation events and speech requests without logging dialogue. No in-game validation yet.

CI validates the DLL and ZIP, publishes versioned prereleases and updates pluginmaster.json only after checking the asset. Change the four-part version in Install-ThaiVoice.ps1 for new releases. The local installer remains available; it is not needed for the public installation route. Build source and changes are reproducible from the pinned upstream and this folder.

## Offline female voice (4.2601.1128.2351)
Select **Thai female - MakHam Paradee (offline, no key)** in the Text-to-Speech tab or `/eglotts`, test, and enable. Includes private Python runtime and PyThaiTTS 1.0.0 with its offline female ONNX model; no Python installation or network for synthesis. It is not Microsoft Premwadee. Existing engine settings are preserved; new users default to OfflineFemale. Build pipeline must pass offline synthesis before publishing. Local source builds require Python 3.12 x64 as well as .NET 10. The translation provider itself may still need Internet.

## 4.2601.1128.2352
Fix TypeInitializationException when Dalamud loads assemblies in memory: resolve bundled offline speech runtime using IDalamudPluginInterface.AssemblyLocation.DirectoryName, not reflection Assembly.Location. Missing files now show a diagnostic without crashing the TTS settings window.
