# Phone Link for Mac — Magisk / KernelSU / APatch Module (Rooted Call Audio)

Enables **true two-way Wi-Fi cellular call audio without speakerphone** on rooted Android phones (such as Redmi 13 5G) by whitelisting:
- `android.permission.CAPTURE_AUDIO_OUTPUT` (clean `VOICE_CALL` downlink capture)
- `android.permission.MODIFY_AUDIO_ROUTING`
- `android.permission.MODIFY_PHONE_STATE`

When installed alongside root (`su`), `CallAudioStreamer.kt` automatically:
1. Skips forcing `isSpeakerphoneOn = true`.
2. Enables `INCALL_MUSIC_UPLINK` mixer controls via `tinymix` (where supported by your SoC/ROM) so your Mac's microphone feeds into the live cellular call.
3. Restores mixer controls to `0` cleanly when the call ends.

## How to Package & Install
```bash
cd magisk-module
zip -r ../PhoneLinkMac-CallAudio-v2.0.0.zip module.prop service.sh system/
```
1. Push `PhoneLinkMac-CallAudio-v2.0.0.zip` to your phone.
2. Open **Magisk / KernelSU / APatch** → **Modules** → **Install from storage** → select the zip.
3. Reboot your phone.
4. Make a test call from Phone Link for Mac — status will show:
   `Call audio active via Wi-Fi (ROOT VOICE_CALL — no speakerphone)`

## Notes
- Optional: unrooted users continue working with normal fallback behavior.
- Exact `tinymix` control names vary across Qualcomm/MediaTek devices; `RootHelper.setInCallMusicUplink()` silently tries common names without crashing if a control is absent.
