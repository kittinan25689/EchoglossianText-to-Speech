# Echoglossian Thai Voice — local build

This branch adds a standalone, self-contained local integration builder. Upstream code and default branch are unchanged. No modified DLL is distributed.

## Windows

Download [Build-ThaiVoice.ps1](Build-ThaiVoice.ps1) using the Raw/download button. Install [.NET 10 SDK x64](https://dotnet.microsoft.com/download/dotnet/10.0) if needed. Open PowerShell in the download folder and run:

```powershell
Unblock-File .\Build-ThaiVoice.ps1
powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\Build-ThaiVoice.ps1
```

The script downloads pinned upstream source, inserts the voice hooks in a separate local folder, builds against Dalamud API 15, checks dependencies, opens the result and copies the DLL path. It does not change your installed game, plugin settings or source repository. Disable stock Echoglossian and ThaiTextToTalk before loading the local DLL in Experimental > Dev Plugin Locations. Type /eglotts, select Windows or Azure, test voice, then enable. Thai SAPI voice or Azure credentials required. Runtime not yet tested.

License notices conflict (CC BY 4.0 in LICENSE.txt; CC BY-NC-ND in source headers/project). Do not share modified source or binaries without clarification. The validation workflow only builds transiently; it does not upload artifacts or releases.
