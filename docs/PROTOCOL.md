# Phone Link for Mac — Wire Protocol (v1)

## Transport & Discovery
- **Discovery**: mDNS / Bonjour service type `_phonelink._tcp.` on the local Wi-Fi network.
- **Transport**: TCP socket with newline-delimited JSON (`\n` after each JSON object, UTF-8).
- **Default Port**: Dynamic (advertised via Bonjour) or `48721` for direct IP fallback.
- **Pairing**: The macOS app generates a 6-digit pairing PIN (and displays a `phonelink://pair?host=<ip>&port=<port>&pin=<pin>` QR payload). The Android app sends a `pair_request` with the PIN; if valid, the Mac responds with `pair_ack` and a persistent `session_token` for future auto-reconnects.

## Message Envelope

Every message is a JSON object with `type`, `timestamp` (Unix ms), and `payload`:

```json
{
  "type": "notification",
  "timestamp": 1765896000000,
  "payload": { ... }
}
```

## Android -> Mac Messages

1. **`pair_request`**
   ```json
   {
     "type": "pair_request",
     "timestamp": 1765896000000,
     "payload": {
       "device_name": "Pixel 8",
       "device_id": "android-uuid",
       "pin": "482910",
       "token": ""
     }
   }
   ```

2. **`device_status`**
   ```json
   {
     "type": "device_status",
     "timestamp": 1765896000000,
     "payload": {
       "device_name": "Pixel 8",
       "battery_level": 84,
       "is_charging": true
     }
   }
   ```

3. **`notification`**
   ```json
   {
     "type": "notification",
     "timestamp": 1765896000000,
     "payload": {
       "id": "notif-123",
       "package_name": "com.whatsapp",
       "app_name": "WhatsApp",
       "title": "Alex",
       "text": "Hey, are you free for a call?",
       "category": "message"
     }
   }
   ```
   `category` is one of `"message"`, `"call"`, `"email"`, `"social"`, `"other"`.

4. **`notification_removed`**
   ```json
   {
     "type": "notification_removed",
     "timestamp": 1765896000000,
     "payload": {
       "id": "notif-123"
     }
   }
   ```

5. **`call_event`**
   ```json
   {
     "type": "call_event",
     "timestamp": 1765896000000,
     "payload": {
       "call_id": "call-456",
       "state": "ringing",
       "phone_number": "+1 555 019 2834",
       "contact_name": "Mom"
     }
   }
   ```
   `state` is one of `"ringing"`, `"offhook"`, `"idle"`, `"missed"`.

6. **`ping`**
   Heartbeat every 20s to keep the socket alive.

## Mac -> Android Messages

1. **`pair_ack`**
   ```json
   {
     "type": "pair_ack",
     "timestamp": 1765896000000,
     "payload": {
       "accepted": true,
       "session_token": "tok_abc123",
       "mac_name": "MacBook Pro"
     }
   }
   ```

2. **`dismiss_notification`**
   ```json
   {
     "type": "dismiss_notification",
     "timestamp": 1765896000000,
     "payload": {
       "id": "notif-123"
     }
   }
   ```

3. **`send_sms`**
   ```json
   {
     "type": "send_sms",
     "timestamp": 1765896000000,
     "payload": {
       "phone_number": "+1 555 019 2834",
       "message": "On my way!"
     }
   }
   ```

4. **`pong`**
   Reply to `ping`.
