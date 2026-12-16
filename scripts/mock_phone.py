#!/usr/bin/env python3
"""
Mock Android Phone simulator for testing Phone Link for Mac locally.
Usage:
  python3 scripts/mock_phone.py --pin 123456
"""

import argparse
import json
import socket
import time
import uuid


def send_msg(sock: socket.socket, msg_type: str, payload: dict) -> None:
    envelope = {
        "type": msg_type,
        "timestamp": int(time.time() * 1000),
        "payload": payload,
    }
    sock.sendall((json.dumps(envelope) + "\n").encode("utf-8"))


def main() -> None:
    parser = argparse.ArgumentParser(description="Simulate an Android phone connecting to Phone Link for Mac.")
    parser.add_argument("--host", default="127.0.0.1", help="Mac IP address (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=48721, help="Mac port (default: 48721)")
    parser.add_argument("--pin", required=True, help="6-digit pairing PIN shown in Phone Link for Mac")
    args = parser.parse_args()

    print(f"Connecting to {args.host}:{args.port}...")
    with socket.create_connection((args.host, args.port), timeout=10) as sock:
        send_msg(
            sock,
            "pair_request",
            {
                "device_name": "Pixel 8 (Simulated)",
                "device_id": "sim-pixel-8",
                "pin": args.pin,
            },
        )
        ack_line = sock.makefile("r", encoding="utf-8").readline()
        print("Mac response:", ack_line.strip())
        ack = json.loads(ack_line)
        if not ack.get("payload", {}).get("accepted"):
            print("Pairing rejected! Check your PIN.")
            return

        send_msg(
            sock,
            "device_status",
            {"device_name": "Pixel 8 (Simulated)", "battery_level": 79, "is_charging": True},
        )
        time.sleep(1)

        send_msg(
            sock,
            "notification",
            {
                "id": str(uuid.uuid4()),
                "package_name": "com.whatsapp",
                "app_name": "WhatsApp",
                "title": "Alex",
                "text": "Hey! Your phone is charging across the room, but you can read this on your Mac.",
                "category": "message",
                "phone_number": "+15550192834",
            },
        )
        time.sleep(2)

        call_id = str(uuid.uuid4())
        print("Simulating incoming call from Mom...")
        send_msg(
            sock,
            "call_event",
            {
                "call_id": call_id,
                "state": "ringing",
                "phone_number": "+15550109999",
                "contact_name": "Mom",
            },
        )
        time.sleep(5)
        send_msg(
            sock,
            "call_event",
            {
                "call_id": call_id,
                "state": "missed",
                "phone_number": "+15550109999",
                "contact_name": "Mom",
            },
        )
        print("Simulation complete. Keeping socket open for 10s...")
        time.sleep(10)


if __name__ == "__main__":
    main()
