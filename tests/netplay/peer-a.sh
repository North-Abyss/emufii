#!/bin/sh
# WireGuard server side of the netplay connectivity test.
set -eu
mkdir -p /shared /etc/wireguard

PRIV=$(wg genkey)
PUB=$(printf '%s' "$PRIV" | wg pubkey)
printf '%s\n' "$PUB" > /shared/peer-a.pub

# Wait for peer-b's public key (chicken-and-egg key exchange, local volume only).
i=0
while [ ! -s /shared/peer-b.pub ]; do
  i=$((i + 1))
  if [ "$i" -gt 60 ]; then echo 'peer-a: timeout waiting for peer-b key' >&2; exit 1; fi
  sleep 1
done
B_PUB=$(cat /shared/peer-b.pub)

cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
PrivateKey = $PRIV
Address = 10.66.1.2/24
ListenPort = 51820
MTU = 1420

[Peer]
PublicKey = $B_PUB
AllowedIPs = 10.66.1.3/32
PersistentKeepalive = 10
EOF

wg-quick up wg0
mkdir -p /www
printf 'emufii-ok\n' > /www/health
printf 'ready\n' > /shared/peer-a.ready

# Serve a tiny "room" health endpoint over the tunnel interface only.
exec python3 -m http.server 8080 --bind 10.66.1.2 --directory /www
