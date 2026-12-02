# Echoglossian Thai Voice (unofficial)
Integrated Thai speech for Echoglossian, based on upstream v4-series at a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1. Original authors and contributors retained. See upstream LICENSE.txt and package UPSTREAM-NOTICE.txt. The root license and source headers are inconsistent; no claim of upstream approval is made.

## Dalamud API 15
After the first successful publish, add:
```
https://raw.githubusercontent.com/kittinan25689/EchoglossianText-to-Speech/refs/heads/thai-voice-local/pluginmaster.json
```
Disable original Echoglossian and ThaiTextToTalk first. In /xlsettings > Experimental > Custom Plugin Repositories add the URL. In /xlplugins install **Echoglossian Thai Voice**. Configure Thai translation again because the internal identity is distinct. Open the **Text-to-Speech** tab in the main Echoglossian configuration (or /eglotts), select Windows (requires compatible Thai SAPI voice) or Azure (requires credentials; sends accepted translations to Azure), test, enable speech. Keep Talk/BattleTalk enabled in the translation settings. The integration does not require clipboard copying. The tab shows received translation events and speech requests without logging dialogue. No in-game validation yet.

CI validates the DLL and ZIP, publishes versioned prereleases and updates pluginmaster.json only after checking the asset. Change the four-part version in Install-ThaiVoice.ps1 for new releases. The local installer remains available; it is not needed for the public installation route. Build source and changes are reproducible from the pinned upstream and this folder.
