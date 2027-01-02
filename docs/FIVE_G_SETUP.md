# Phone Link for Mac — Low-Latency 5G Setup Guide

Phone Link for Mac stays **100% local Wi-Fi only by default** (zero cloud servers, zero accounts, zero telemetry).
If you want to connect your Android phone over **5G / cellular** (including low-latency game mirroring) using your **own self-hosted VM** (for example, an Azure for Students VM in Central India), use this split-tunnel WireGuard setup.

> **Security rule:** Never expose TCP ports `48721–48724` directly to the public internet. All four ports run inside the encrypted WireGuard tunnel (only UDP `51820` is exposed).

---

## Why WireGuard Beats a Custom TCP/TLS Relay for Games

| Factor | WireGuard Hub (UDP `51820`) | Custom TCP/TLS Relay |
| --- | --- | --- |
| **Packet loss on 5G** | **UDP** — no TCP-over-TCP stalls | Double congestion control + head-of-line blocking |
| **Latency overhead** | Kernel-space (~1–2 ms) | Userspace proxy + TLS copies |
| **Normal game/web traffic** | **Split-tunnel** (`10.77.77.0/24` only) stays direct on 5G | Often double-routed |
| **Peer authentication** | Fixed virtual IPs (`10.77.77.2` / `10.77.77.3`) keep `PeerGuard` strict | Needs extra proxy token auth |
| **Indian 5G reliability** | Tuned `MTU = 1280` prevents Jio/Airtel UDP drops | Fragile under 5G handoffs |

---

## 1. Set Up Your Azure VM (`Internet` — Central India)

1. Confirm the VM has a **Static Public IP** and a free-tier eligible size (e.g., `B1s`, `B2ats v2`, or `B2pts v2`).
2. Copy and run [setup_azure_wireguard.sh](../scripts/setup_azure_wireguard.sh) on the VM:
   ```bash
   scp scripts/setup_azure_wireguard.sh <USER>@<AZURE_PUBLIC_IP>:~/
   ssh <USER>@<AZURE_PUBLIC_IP> "sudo bash ~/setup_azure_wireguard.sh"
   ```
3. The script automatically:
   - Installs WireGuard + `qrencode`
   - Applies BBR + `fq` + 16 MB UDP buffers + IPv4 forwarding
   - Locks tunnel MTU to **`1280`** (prevents silent Jio/Airtel 5G fragmentation drops)
   - Generates **split-tunnel** configs for Mac (`10.77.77.2`) and Android (`10.77.77.3`)
   - Prints a **QR code** directly in the terminal for your Android phone

---

## 2. Lock Down `Internet-nsg` (Azure Firewall)

From your local terminal (with Azure CLI logged in):

```bash
# 1. Allow ONLY WireGuard UDP 51820 from anywhere
az network nsg rule create \
  -g Internet --nsg-name Internet-nsg \
  -n Allow-WireGuard-5G --priority 1000 \
  --protocol Udp --destination-port-ranges 51820 \
  --source-address-prefixes '*' --access Allow --direction Inbound

# 2. Restrict SSH (22) to your own IP only (replace <YOUR_IP>/32)
az network nsg rule create \
  -g Internet --nsg-name Internet-nsg \
  -n Allow-SSH-MyIP --priority 1010 \
  --protocol Tcp --destination-port-ranges 22 \
  --source-address-prefixes '<YOUR_IP>/32' --access Allow --direction Inbound
```

**Do NOT** add inbound rules for `48721`, `48722`, `48723`, or `48724`.

---

## 3. Connect Your Mac & Android Phone

1. **Mac:** Install WireGuard from the App Store (or `wireguard-tools`), import `/root/phonelink-wg/mac.conf` (tunnel IP `10.77.77.2`), and activate it.
2. **Android (e.g., Redmi 13 5G):** Install the official WireGuard app, scan the QR code printed by the script (tunnel IP `10.77.77.3`), and activate it.
3. **In Phone Link for Mac (Android app):**
   - Keep **Mac IP** as your home Wi-Fi IP (e.g., `192.168.1.42`) — Bonjour still finds it automatically at home.
   - Set **5G / WireGuard Mac IP** to **`10.77.77.2`**.
   - Turn on **Low-Latency 5G Game Mode** for adaptive frame pacing, lower bufferbloat, and reduced egress usage.
   - Tap **Connect to Mac**. Phone Link automatically tries:
     1. Live Bonjour LAN IP (fastest at home)
     2. Saved Wi-Fi host IP
     3. **5G / WireGuard Mac IP (`10.77.77.2`)**
     4. Bluetooth LE / Classic RFCOMM fallback

---

## 4. What Phone Link Optimizes Automatically

- **`TCP_NODELAY` on both ends** (`48721` control/touch + `48724` screen mirror + `48722` audio) — eliminates Nagle's 40–200 ms input/frame delay.
- **Latest-frame-wins on macOS** (`ScreenMirrorServer`) — if 5G delivers a burst of buffered frames after a lag spike, stale frames are dropped so only the newest frame renders.
- **Adaptive 5G / Game Mode on Android** (`ScreenMirrorService`) — caps socket send buffer (`32 KB`) to kill bufferbloat, dynamically steps frame interval (`28 ms–110 ms`) and JPEG quality (`38–54`) based on real TCP send time, and cuts Azure egress usage.

---

## 5. Optional: Zero-Hop Direct P2P (Even Lower Ping)

A WireGuard hub routes `Phone → Azure Central India → Mac` (one extra hop, typically ~25–60 ms in India).
If you want **0-hop direct P2P** when NAT allows it (and fallback to your Azure VM only when symmetric CGNAT blocks direct UDP):
- Install **Tailscale** on Mac + Android (uses WireGuard + STUN hole-punching).
- Optionally run a self-hosted **DERP relay** (`derper`) on your Central India Azure VM so relayed fallback stays in India instead of a distant public relay.
- Use the Mac's Tailscale IP (`100.x.y.z`) in the **5G / WireGuard Mac IP** field in Phone Link.

---

## 6. Azure Egress & Cost Sanity Check

- Azure for Students gives **100 GB/month free outbound egress**.
- Control, notifications, SMS, and clipboard use **< 50 MB/month**.
- Call/media audio (`16 kHz` mono PCM) uses **~115 MB/hour**.
- Screen mirroring with **Low-Latency 5G Game Mode ON** uses significantly less egress than full-quality Wi-Fi casting — turn off casting when idle and set a **\$10 / \$25 / \$50** budget alert in Azure Cost Management.

---

## 7. Fallback When UDP 51820 Is Blocked: SSH TCP/22 Bridge

Some networks (hostel/campus Wi-Fi, restrictive routers) block outbound UDP `51820`, so the Mac cannot join `wg0`. If the phone's WireGuard tunnel is active and SSH TCP `22` to the Azure VM works, use [scripts/connect_azure_ssh.sh](../scripts/connect_azure_ssh.sh):

```bash
# One-time (idempotent) Azure VM setup: sshd GatewayPorts=clientspecified +
# wg0-only DNAT 10.77.77.2:48721-48724 -> 10.77.77.1:48721-48724 (persisted in wg0.conf)
./scripts/connect_azure_ssh.sh --setup

# Start/stop the reverse tunnel (binds sshd on wg0 only, bridged to Mac 127.0.0.1)
./scripts/connect_azure_ssh.sh --daemon
./scripts/connect_azure_ssh.sh --status
./scripts/connect_azure_ssh.sh --stop
```

- **Phone:** keep **5G / WireGuard Mac IP** as `10.77.77.2` (already the default). Its WireGuard tunnel still goes to Azure UDP `51820` as before.
- **Packet path:** `Phone 10.77.77.3 -> Azure wg0 DNAT -> 10.77.77.1:48721-48724 (sshd) -> SSH reverse tunnel -> Mac 127.0.0.1:48721-48724`.
- **Security:** only TCP `48721-48724` inside `wg0` are forwarded; nothing is exposed on the Azure public interface and no internet/web proxy is created. `GatewayPorts clientspecified` only applies to the key-authenticated `azureuser`; the bridge binds `10.77.77.1` inside `wg0`. Requires SSH key auth (password auth stays disabled) and NSG SSH `22` restricted to your IP. Default key path: `~/.ssh/azure_internet_key.pem` (override with `PHONELINK_SSH_KEY`).
- **Note:** `PhoneLinkMac` currently listens on TCP `48721`, `48723`, and `48724`; `48722` (call audio) is only reachable when the Mac app's audio listener is running.
