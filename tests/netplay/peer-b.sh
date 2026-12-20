#!/bin/sh
# WireGuard client side of the netplay connectivity test. Exits non-zero on failure.
set -eu
mkdir -p /shared /etc/wireguard

PRIV=$(wg genkey)
PUB=$(printf '%s' "$PRIV" | wg pubkey)
printf '%s\n' "$PUB" > /shared/peer-b.pub

i=0
while [ ! -s /shared/peer-a.ready ]; do
  i=$((i + 1))
  if [ "$i" -gt 60 ]; then echo 'peer-b: timeout waiting for peer-a' >&2; exit 1; fi
  sleep 1
done
A_PUB=$(cat /shared/peer-a.pub)

cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
PrivateKey = $PRIV
Address = 10.66.1.3/24
MTU = 1420

[Peer]
PublicKey = $A_PUB
Endpoint = 172.30.0.10:51820
AllowedIPs = 10.66.1.2/32
PersistentKeepalive = 10
EOF

wg-quick up wg0

# Retry until the handshake completes and the room health endpoint answers.
BODY=''
i=0
while [ "$i" -lt 30 ]; do
  BODY=$(curl -fsS --max-time 3 http://10.66.1.2:8080/health 2>/dev/null || true)
  if [ "$BODY" = 'emufii-ok' ]; then break; fi
  i=$((i + 1))
  sleep 1
done

wg show wg0 > /shared/wg-show.txt
if [ "$BODY" != 'emufii-ok' ]; then
  echo 'peer-b: tunnel/HTTP check failed' >&2
  cat /shared/wg-show.txt >&2
  exit 1
fi

printf '{"handshake":true,"http":"%s","source":"tests/netplay"}\n' "$BODY" > /shared/result.json
printf 'NETPLAY-TEST-PASS: WireGuard handshake + room HTTP over tunnel\n'
