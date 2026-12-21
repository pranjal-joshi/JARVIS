#!/usr/bin/env bash
# Create a self-signed certificate for the LAN HTTPS dev proxy (scripts/dev/lan-https.mjs).
# Generates .certs/lan.key and .certs/lan.crt with the Mac's LAN IP in the SAN so the phone
# can open https://<mac-ip>:3443. Re-run with --force after the LAN IP changes.
#   scripts/dev/make-cert.sh
#   LAN_IP=192.168.1.20 scripts/dev/make-cert.sh --force
set -euo pipefail
cd "$(dirname "$0")/../.."

force=0
case "${1:-}" in
  "") ;;
  --force) force=1 ;;
  *) echo "Usage: scripts/dev/make-cert.sh [--force]" >&2; exit 2 ;;
esac

mkdir -p .certs
if [[ -f .certs/lan.key && -f .certs/lan.crt && $force -eq 0 ]]; then
  echo ".certs/lan.crt and .certs/lan.key already exist; leaving them alone (use --force to regenerate)."
  exit 0
fi

lan_ip="${LAN_IP:-}"
if [[ -z "$lan_ip" ]]; then
  iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}' || true)
  for dev in ${iface:-} en0 en1; do
    ip=$(ipconfig getifaddr "$dev" 2>/dev/null || true)
    if [[ -n "$ip" ]]; then
      lan_ip=$ip
      break
    fi
  done
fi
if [[ -z "$lan_ip" ]]; then
  echo "Could not detect this Mac's LAN IP. Re-run with LAN_IP=<mac-ip> scripts/dev/make-cert.sh" >&2
  exit 1
fi

conf=$(mktemp "${TMPDIR:-/tmp}/jarvis-lan-cert.XXXXXX")
trap 'rm -f "$conf"' EXIT
cat > "$conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_req
prompt = no
[dn]
CN = JARVIS LAN
[v3_req]
basicConstraints = CA:FALSE
keyUsage = digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt
[alt]
DNS.1 = localhost
IP.1 = 127.0.0.1
IP.2 = $lan_ip
EOF

openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 825 \
  -keyout .certs/lan.key -out .certs/lan.crt -config "$conf" >/dev/null 2>&1
chmod 700 .certs
chmod 600 .certs/lan.key .certs/lan.crt
echo "Created .certs/lan.crt for $lan_ip (and localhost)."
echo "Next: LAN_ALLOW='<phone IP>' UI_PORT=3000 node scripts/dev/lan-https.mjs"
echo "Then open https://$lan_ip:3443 on the phone (accept the self-signed certificate warning)."
