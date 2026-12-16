# Phone Link for Mac — Wire Protocol (v2.0)

## Transports
1. **Control & Messaging**: TCP port `48721` (Bonjour `_phonelink._tcp.`), newline-delimited JSON (`\n`).
2. **Call Audio Stream**: TCP port `48722`, raw 16kHz 16-bit mono PCM.
3. **File & Photo Transfer**: TCP port `48723`, header line JSON (`{"direction":"push","file_name":"...","file_size":12345,"mime_type":"...","transfer_id":"..."}\n`) followed by raw binary bytes.

## v2.0 Capabilities
- **Dialer & Contacts**: `contacts_sync`, `request_contacts`, `make_call` (`phone_number`), `call_action` (`answer` / `reject` / `end`).
- **SMS / Google Messages**: `sms_history`, `sms_received`, `request_sms_history`, `send_sms`.
- **Google Photos / Gallery Sync**: `photos_list` (thumbnails base64), `request_photos`, `request_full_photo` (`photo_id`), `photo_full` (base64 JPEG).
- **File Sharing**: `file_offer` / binary stream on port `48723` (Mac <-> Android).
- **Clipboard Sync**: `clipboard_update` (`text`).
- **Find My Phone & Media Remote**: `ring_phone` (`active`: true/false), `media_control` (`action`: `play_pause` | `next` | `prev` | `vol_up` | `vol_down`).
- **Privacy**: Local Wi-Fi only (no cloud relay), 6-digit PIN + persistent session token, Mac privacy lock mode.
