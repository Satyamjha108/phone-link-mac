# Bluetooth HFP Hands-Free (HF) Module — Option 3

Experimental pure-Swift `IOBluetooth` Hands-Free Profile implementation (`macos-app/Sources/PhoneLinkCore/HfpHandsFreeServer.swift`) targeting **unrooted Android (and iPhone) cellular call control** without extra hardware.

## What Is Implemented Now
- Publishes standard **HFP Hands-Free (`0x111E`) + Generic Audio (`0x1203`)** SDP record (HFP 1.7) on RFCOMM channels `9...16` (isolated from `BluetoothServer` channels `1...8`).
- Full **`HfpSlcStateMachine`** (unit-tested in `HfpHandsFreeTests.swift`):
  - `AT+BRSF` feature negotiation
  - `AT+BAC=1,2` / `+BCS` wideband `mSBC (16 kHz)` & `CVSD (8 kHz)` codec negotiation
  - `AT+CIND=?` / `AT+CIND?` / `AT+CMER` indicator mapping
  - `+CIEV` call state transitions (`idle`, `ringing`, `active`)
  - `+CLIP` caller ID extraction
  - `ATA` (answer), `AT+CHUP` (hang up), `ATD<num>;` (dial), `AT+VGS`/`AT+VGM` volume sync
- Transparent state reporting if macOS `bluetoothd` blocks the HFP HF SDP record (`.blocked(reason:)`).

## Next Step (SCO Audio Channel)
Once tested on your Mac + unrooted Android phone to confirm `bluetoothd` allows the HF SDP record and RFCOMM SLC channel:
1. Hook `HfpHandsFreeServer` into `PhoneLinkStore` behind an opt-in **"Experimental Bluetooth Call Mode"** toggle.
2. Probe synchronous SCO/eSCO audio device attachment on your macOS version (`AVAudioEngine` route change vs. private IOBluetooth SCO channel).
3. If `bluetoothd` blocks raw SCO on macOS, pair this with Option 2 (optional Magisk `priv-app` module for rooted Android users).
