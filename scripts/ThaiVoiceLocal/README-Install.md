# Local installer and Dalamud repository
This builds a personal-use copy on your Windows PC, without distributing modified upstream DLLs. The local repository uses a distinct internal name and binds only to 127.0.0.1, not your LAN. No original config or game files are modified. The license notices in upstream remain contradictory.
1. Download Install-ThaiVoice.ps1 (Raw). Run it in Windows PowerShell from its download folder:
```powershell
Unblock-File .\Install-ThaiVoice.ps1
powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\Install-ThaiVoice.ps1
```
It checks .NET 10 and may install the official SDK via winget, builds the plugin, verifies a local ZIP and pluginmaster, and starts a loopback server. Keep the console open during install/update. URL: http://127.0.0.1:18765/pluginmaster.json
Disable both original Echoglossian and ThaiTextToTalk first, add URL via /xlsettings > Experimental > Custom Plugin Repositories, search Echoglossian Thai Voice, Install. Because internal name differs, configure translation again; no settings/secrets are migrated. Open /eglotts, select a compatible Thai SAPI voice or Azure credentials, Test Thai voice and Enable Thai speech. Re-run script to serve existing same-version package; -Rebuild forces a fresh build. The local repo must run when Dalamud checks updates; do not expose it on a network. No public Release or modified DLL upload. CI validates build/package, not in-game behavior.
