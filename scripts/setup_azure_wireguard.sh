#!/usr/bin/env bash
# Low-latency WireGuard 5G hub setup for Phone Link for Mac (Azure Ubuntu VM).
#
# Tuned for Indian 5G carriers (Jio / Airtel CGNAT + IPv6/NAT64):
#   - Single public UDP port 51820 (never exposes plaintext TCP 48721-48724!)
#   - MTU = 1280 to avoid silent UDP fragmentation drops on 5G
#   - TCP BBR + fq qdisc + 16 MB UDP socket buffers for minimal jitter
#   - PersistentKeepalive = 25s to keep carrier CGNAT pinhole alive
#   - Fixed virtual IPs so Mac PeerGuard always authenticates the phone:
#       Hub (Azure VM) : 10.77.77.1/24
#       Mac            : 10.77.77.2/32
#       Android (5G)   : 10.77.77.3/32
#
# Usage (on your Azure Ubuntu VM):
#   sudo bash setup_azure_wireguard.sh [PUBLIC_IP_OR_HOSTNAME]
#
# Idempotent: preserves existing keys in /root/phonelink-wg on re-run.

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root: sudo bash $0 [PUBLIC_IP_OR_HOSTNAME]" >&2
  exit 1
fi

WG_IF="${WG_IF:-wg0}"
WG_PORT="${WG_PORT:-51820}"
WG_MTU="${WG_MTU:-1280}"
SUBNET_PREFIX="${SUBNET_PREFIX:-10.77.77}"
OUT_DIR="/root/phonelink-wg"
SERVER_IP="${SUBNET_PREFIX}.1"
MAC_IP="${SUBNET_PREFIX}.2"
ANDROID_IP="${SUBNET_PREFIX}.3"

ENDPOINT_HOST="${1:-}"
if [[ -z "${ENDPOINT_HOST}" ]]; then
  # Try Azure Instance Metadata Service (IMDS) first, fall back to public IP lookup.
  ENDPOINT_HOST="$(curl -fsS --max-time 3 -H Metadata:true \
    'http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress/0/publicIpAddress?api-version=2021-02-01&format=text' \
    2>/dev/null || true)"
fi
if [[ -z "${ENDPOINT_HOST}" ]]; then
  ENDPOINT_HOST="$(curl -fsS --max-time 4 https://api.ipify.org 2>/dev/null || true)"
fi
if [[ -z "${ENDPOINT_HOST}" ]]; then
  echo "ERROR: Could not detect public IP. Re-run as: sudo bash $0 <PUBLIC_IP_OR_DOMAIN>" >&2
  exit 1
fi

DEFAULT_NIC="$(ip -o -4 route show to default | awk '{print $5; exit}')"
if [[ -z "${DEFAULT_NIC}" ]]; then
  echo "ERROR: Could not detect default network interface." >&2
  exit 1
fi

echo "==> Installing WireGuard & tooling on interface ${DEFAULT_NIC} (endpoint ${ENDPOINT_HOST}:${WG_PORT})..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends wireguard wireguard-tools qrencode iproute2 iptables

echo "==> Applying low-latency 5G kernel sysctl tuning..."
cat >/etc/sysctl.d/99-phonelink-5g.conf <<'EOF'
# Forwarding between Phone Link peers
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 0

# Larger UDP socket buffers prevent packet drops during 5G bursts
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.core.netdev_max_backlog = 5000

# Low-latency queue discipline + BBR congestion control
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
EOF
sysctl --system >/dev/null

echo "==> Generating WireGuard keys in ${OUT_DIR} (mode 0700)..."
mkdir -p "${OUT_DIR}"
chmod 700 "${OUT_DIR}"
umask 077

gen_keypair() {
  local name="$1"
  if [[ ! -s "${OUT_DIR}/${name}.key" ]]; then
    wg genkey | tee "${OUT_DIR}/${name}.key" | wg pubkey >"${OUT_DIR}/${name}.pub"
  fi
}

gen_keypair server
gen_keypair mac
gen_keypair android
if [[ ! -s "${OUT_DIR}/mac.psk" ]]; then wg genpsk >"${OUT_DIR}/mac.psk"; fi
if [[ ! -s "${OUT_DIR}/android.psk" ]]; then wg genpsk >"${OUT_DIR}/android.psk"; fi

SERVER_PRIV="$(cat "${OUT_DIR}/server.key")"
SERVER_PUB="$(cat "${OUT_DIR}/server.pub")"
MAC_PRIV="$(cat "${OUT_DIR}/mac.key")"
MAC_PUB="$(cat "${OUT_DIR}/mac.pub")"
MAC_PSK="$(cat "${OUT_DIR}/mac.psk")"
ANDROID_PRIV="$(cat "${OUT_DIR}/android.key")"
ANDROID_PUB="$(cat "${OUT_DIR}/android.pub")"
ANDROID_PSK="$(cat "${OUT_DIR}/android.psk")"

echo "==> Writing /etc/wireguard/${WG_IF}.conf..."
cat >"/etc/wireguard/${WG_IF}.conf" <<EOF
[Interface]
Address = ${SERVER_IP}/24
ListenPort = ${WG_PORT}
PrivateKey = ${SERVER_PRIV}
MTU = ${WG_MTU}
SaveConfig = false

# Allow direct encrypted peer-to-peer routing strictly inside the WireGuard subnet
PostUp = iptables -A FORWARD -i %i -o %i -s ${SUBNET_PREFIX}.0/24 -d ${SUBNET_PREFIX}.0/24 -j ACCEPT
PostDown = iptables -D FORWARD -i %i -o %i -s ${SUBNET_PREFIX}.0/24 -d ${SUBNET_PREFIX}.0/24 -j ACCEPT
EOF

cat >>"/etc/wireguard/${WG_IF}.conf" <<EOF

# Mac (PhoneLinkMac host — static tunnel IP ${MAC_IP})
[Peer]
PublicKey = ${MAC_PUB}
PresharedKey = ${MAC_PSK}
AllowedIPs = ${MAC_IP}/32

# Android (Phone Link companion — static tunnel IP ${ANDROID_IP})
[Peer]
PublicKey = ${ANDROID_PUB}
PresharedKey = ${ANDROID_PSK}
AllowedIPs = ${ANDROID_IP}/32
EOF
chmod 600 "/etc/wireguard/${WG_IF}.conf"

echo "==> Writing client profiles (split-tunnel: ONLY ${SUBNET_PREFIX}.0/24 goes through Azure!)..."
# Split tunnel is CRITICAL: normal internet/game traffic stays direct on 5G/Wi-Fi.
# Only Phone Link traffic between ${MAC_IP} and ${ANDROID_IP} traverses Azure.
cat >"${OUT_DIR}/mac.conf" <<EOF
[Interface]
PrivateKey = ${MAC_PRIV}
Address = ${MAC_IP}/32
MTU = ${WG_MTU}

[Peer]
PublicKey = ${SERVER_PUB}
PresharedKey = ${MAC_PSK}
Endpoint = ${ENDPOINT_HOST}:${WG_PORT}
AllowedIPs = ${SUBNET_PREFIX}.0/24
PersistentKeepalive = 25
EOF

cat >"${OUT_DIR}/android.conf" <<EOF
[Interface]
PrivateKey = ${ANDROID_PRIV}
Address = ${ANDROID_IP}/32
MTU = ${WG_MTU}

[Peer]
PublicKey = ${SERVER_PUB}
PresharedKey = ${ANDROID_PSK}
Endpoint = ${ENDPOINT_HOST}:${WG_PORT}
AllowedIPs = ${SUBNET_PREFIX}.0/24
PersistentKeepalive = 25
EOF
chmod 600 "${OUT_DIR}/mac.conf" "${OUT_DIR}/android.conf"

# If UFW is active, allow only WireGuard UDP port.
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "==> Allowing UDP ${WG_PORT} through UFW..."
  ufw allow "${WG_PORT}/udp" comment 'Phone Link WireGuard 5G'
fi

echo "==> Enabling & starting wg-quick@${WG_IF}..."
systemctl enable "wg-quick@${WG_IF}" >/dev/null
if systemctl is-active --quiet "wg-quick@${WG_IF}"; then
  systemctl restart "wg-quick@${WG_IF}"
else
  systemctl start "wg-quick@${WG_IF}"
fi

echo ""
echo "=================================================================="
echo "Phone Link 5G WireGuard Hub is LIVE on ${ENDPOINT_HOST}:${WG_PORT}"
echo "  Hub IP     : ${SERVER_IP}/24  (MTU ${WG_MTU})"
echo "  Mac IP     : ${MAC_IP}  -> copy ${OUT_DIR}/mac.conf"
echo "  Android IP : ${ANDROID_IP}  -> scan QR below in WireGuard app"
echo "=================================================================="
echo ""
echo "--- Scan with WireGuard Android app (split-tunnel, 5G optimized) ---"
qrencode -t ansiutf8 <"${OUT_DIR}/android.conf"
echo ""
echo "--- Copy to your Mac securely (do NOT commit or share) ---"
echo "  scp <USER>@${ENDPOINT_HOST}:${OUT_DIR}/mac.conf ~/Downloads/phonelink-mac.conf"
echo ""
echo "--- Lock down Azure NSG ('Internet-nsg') from your local machine ---"
echo "  az network nsg rule create -g Internet --nsg-name Internet-nsg \\"
echo "    -n Allow-WireGuard-5G --priority 1000 --protocol Udp \\"
echo "    --destination-port-ranges ${WG_PORT} --source-address-prefixes '*' \\"
echo "    --access Allow --direction Inbound"
echo ""
echo "  # IMPORTANT: Lock SSH (22) to your current IP & NEVER open TCP 48721-48724!"
echo ""
echo "--- In Phone Link Android app ---"
echo "  5G / WireGuard Mac IP : ${MAC_IP}"
echo "  Low-Latency Game Mode : ON"
echo "=================================================================="
