#!/usr/bin/env bash
# Phone Link for Mac — SSH TCP/22 fallback bridge to the Azure WireGuard hub.
#
# For networks that block outbound UDP 51820 (e.g. hostel Wi-Fi):
#   Phone (10.77.77.3, WireGuard) -> Azure hub wg0 (10.77.77.1)
#   Azure DNAT: 10.77.77.2:48721-48724 -> 10.77.77.1:48721-48724 (sshd reverse tunnel)
#   SSH reverse tunnel -> Mac PhoneLinkMac (127.0.0.1:48721-48724)
#
# The phone keeps using its existing "5G / WireGuard Mac IP" = 10.77.77.2.
# Only Phone Link ports 48721-48724 are bridged, only inside wg0 / SSH.
#
# Usage:
#   ./connect_azure_ssh.sh --setup     # one-time (idempotent) Azure VM config
#   ./connect_azure_ssh.sh             # run reverse tunnel in foreground
#   ./connect_azure_ssh.sh --daemon    # run reverse tunnel in background
#   ./connect_azure_ssh.sh --status    # tunnel + Azure WireGuard peer status
#   ./connect_azure_ssh.sh --stop      # stop background tunnel
#
# Env overrides: PHONELINK_AZURE_HOST, PHONELINK_AZURE_USER, PHONELINK_SSH_KEY.

set -euo pipefail

AZURE_HOST="${PHONELINK_AZURE_HOST:-52.172.250.82}"
AZURE_USER="${PHONELINK_AZURE_USER:-azureuser}"
SSH_KEY="${PHONELINK_SSH_KEY:-$HOME/.ssh/azure_internet_key.pem}"
HUB_IP="${PHONELINK_HUB_WG_IP:-10.77.77.1}"
MAC_IP="${PHONELINK_MAC_WG_IP:-10.77.77.2}"
PHONE_IP="${PHONELINK_PHONE_WG_IP:-10.77.77.3}"
PORTS=(48721 48722 48723 48724)
DPORT_RANGE="48721:48724"

STATE_DIR="${PHONELINK_STATE_DIR:-$HOME/.local/state/phonelink-ssh-bridge}"
PID_FILE="$STATE_DIR/tunnel.pid"
LOG_FILE="$STATE_DIR/tunnel.log"
SCRIPT_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

SSH_OPTS=(
  -i "$SSH_KEY"
  -o BatchMode=yes
  -o IdentitiesOnly=yes
  -o ConnectTimeout=10
  -o ServerAliveInterval=15
  -o ServerAliveCountMax=3
  -o TCPKeepAlive=yes
)

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

require_key() {
  if [[ ! -r "$SSH_KEY" ]]; then
    echo "ERROR: SSH key not readable: $SSH_KEY" >&2
    exit 1
  fi
}

is_running() {
  [[ -f "$PID_FILE" ]] || return 1
  local pid
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

run_tunnel_foreground() {
  require_key
  local args=("${SSH_OPTS[@]}" -N -T -o ExitOnForwardFailure=yes)
  local port
  for port in "${PORTS[@]}"; do
    args+=(-R "${HUB_IP}:${port}:127.0.0.1:${port}")
  done
  args+=("${AZURE_USER}@${AZURE_HOST}")
  exec ssh "${args[@]}"
}

setup_server() {
  require_key
  echo "==> Configuring Azure hub ${AZURE_HOST} (idempotent)..."
  ssh "${SSH_OPTS[@]}" "${AZURE_USER}@${AZURE_HOST}" \
    "sudo bash -s -- '${HUB_IP}' '${MAC_IP}' '${DPORT_RANGE}'" <<'REMOTE'
set -euo pipefail
HUB_IP="$1"
MAC_IP="$2"
DPORTS="$3"

# 1) sshd: allow `ssh -R <hub-wg-ip>:port:...` to bind the WireGuard hub address.
mkdir -p /etc/ssh/sshd_config.d
cat >/etc/ssh/sshd_config.d/10-phonelink-clientspecified.conf <<'EOF'
# Phone Link for Mac: bind SSH reverse tunnels on the WireGuard hub IP only
GatewayPorts clientspecified
EOF
sshd -t
systemctl reload ssh 2>/dev/null || systemctl reload sshd
echo "    sshd GatewayPorts: $(sshd -T | awk '/^gatewayports /{print $2}')"

# 2) DNAT inside wg0 only: Mac's static WG IP (10.77.77.2) -> hub tunnel listeners.
if ! iptables -t nat -C PREROUTING -i wg0 -d "${MAC_IP}/32" -p tcp --dport "${DPORTS}" -j DNAT --to-destination "${HUB_IP}" 2>/dev/null; then
  iptables -t nat -A PREROUTING -i wg0 -d "${MAC_IP}/32" -p tcp --dport "${DPORTS}" -j DNAT --to-destination "${HUB_IP}"
fi

# 3) Persist across wg-quick restarts/reboots via wg0.conf hooks (never prints keys).
python3 - "${HUB_IP}" "${MAC_IP}" "${DPORTS}" <<'PY'
import sys
from pathlib import Path

hub_ip, mac_ip, dports = sys.argv[1:4]
conf = Path('/etc/wireguard/wg0.conf')
text = conf.read_text()
marker = 'phonelink-ssh-bridge'
if marker in text:
    print('    wg0.conf: hooks already present')
    raise SystemExit(0)

base = f"iptables -t nat {{op}} PREROUTING -i %i -d {mac_ip}/32 -p tcp --dport {dports} -j DNAT --to-destination {hub_ip}"
post_up = f"PostUp = {base.format(op='-C')} 2>/dev/null || {base.format(op='-A')} # {marker}"
post_down = f"PostDown = {base.format(op='-D')} 2>/dev/null || true # {marker}"

lines = text.splitlines()
out, inserted = [], False
for line in lines:
    out.append(line)
    if not inserted and line.startswith('PostDown =') and 'FORWARD' in line:
        out += [post_up, post_down]
        inserted = True
if not inserted:
    out = []
    for line in lines:
        if line.strip() == '[Peer]' and not inserted:
            out += [post_up, post_down, '']
            inserted = True
        out.append(line)
conf.write_text('\n'.join(out) + '\n')
print('    wg0.conf: added ssh-bridge hooks')
PY

echo "    NAT rule: $(iptables -t nat -S PREROUTING | grep -F "d ${MAC_IP}/32" | head -1)"
REMOTE
  echo "==> Server ready. Start the tunnel with: $0 --daemon"
}

start_daemon() {
  require_key
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
  if is_running; then
    echo "Tunnel already running (pid $(cat "$PID_FILE"))."
    return 0
  fi
  : >"$LOG_FILE"
  nohup bash -c 'exec "$@"' _ "$SCRIPT_SELF" --foreground >"$LOG_FILE" 2>&1 &
  echo $! >"$PID_FILE"
  sleep 2
  if is_running; then
    echo "Tunnel running (pid $(cat "$PID_FILE")). Log: $LOG_FILE"
  else
    echo "ERROR: tunnel failed to start:" >&2
    cat "$LOG_FILE" >&2 || true
    rm -f "$PID_FILE"
    exit 1
  fi
}

stop_daemon() {
  if ! is_running; then
    echo "No background tunnel running."
    rm -f "$PID_FILE"
    return 0
  fi
  local pid
  pid="$(cat "$PID_FILE")"
  kill "$pid" 2>/dev/null || true
  sleep 1
  if kill -0 "$pid" 2>/dev/null; then
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$PID_FILE"
  echo "Stopped tunnel (pid $pid)."
}

status() {
  require_key
  if is_running; then
    echo "Tunnel: RUNNING (pid $(cat "$PID_FILE"))"
  else
    echo "Tunnel: stopped"
  fi
  echo "--- Azure hub ---"
  ssh "${SSH_OPTS[@]}" "${AZURE_USER}@${AZURE_HOST}" \
    "bash -s -- '${HUB_IP}' '${PHONE_IP}'" <<'REMOTE'
set -euo pipefail
HUB_IP="$1"
PHONE_IP="$2"
echo "Listeners (expect sshd on ${HUB_IP}:48721-48724):"
sudo ss -ltn | awk -v ip="${HUB_IP}:" 'NR==1 || $4 ~ ("^" ip "4872[1-4]$")'
echo "WireGuard peers (latest handshake age / rx / tx):"
now="$(date +%s)"
sudo wg show wg0 dump | awk -F'\t' -v now="$now" 'NR>1 {age = ($5 == 0 ? "never" : now - $5 "s ago"); printf "  %-32s handshake=%-10s rx=%s tx=%s\n", $4, age, $6, $7}'
if timeout 3 bash -c "exec 3<>/dev/tcp/${PHONE_IP}/48721" 2>/dev/null; then
  echo "Phone ${PHONE_IP}:48721 reachable"
else
  echo "Phone ${PHONE_IP}:48721 no response (phone WG peer silent or Phone Link app not listening; phone dials 10.77.77.2 once its VPN is active)"
fi
REMOTE
}

case "${1:-}" in
  --setup) setup_server ;;
  --foreground) run_tunnel_foreground ;;
  --daemon) start_daemon ;;
  --stop) stop_daemon ;;
  --status) status ;;
  -h|--help) usage ;;
  "")
    echo "Bridging PhoneLinkMac 127.0.0.1:48721-48724 <-> Azure ${HUB_IP}:48721-48724 (phone ${PHONE_IP})"
    echo "Phone '5G / WireGuard Mac IP' must be ${MAC_IP}. Press Ctrl-C to stop."
    run_tunnel_foreground
    ;;
  *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
esac
