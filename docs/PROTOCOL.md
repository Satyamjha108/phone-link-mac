# Phone Link for Mac — Wire Protocol (v1.1)

## Transport & Discovery
- **Control & Messaging**: TCP port `48721` (advertised via Bonjour `_phonelink._tcp.`), newline-delimited JSON (`\n`).
- **Call Audio Stream**: TCP port `48722`, raw 16-bit signed little-endian PCM, 16,000 Hz, mono (`16kHz / 16-bit / 1ch`). Both Mac and Android stream frames of 640 bytes (20 ms) while a call is active (`offhook`).

## New Messages in v1.1

### Android -> Mac
- **`sms_history`**: Batch of recent SMS messages (`id`, `thread_id`, `phone_number`, `contact_name`, `body`, `date_ms`, `is_outgoing`).
- **`sms_received`**: Real-time incoming SMS (`id`, `thread_id`, `phone_number`, `contact_name`, `body`, `date_ms`, `is_outgoing: false`).

### Mac -> Android
- **`request_sms_history`**: Requests the phone to sync recent SMS threads (`limit`: e.g. `200`).
- **`call_action`**: Answer, reject, or end an active call (`call_id`, `action`: `"answer"` | `"reject"` | `"end"`).
- **`audio_control`**: Start/stop the PCM audio bridge on port `48722` (`enabled`: `true` | `false`).
