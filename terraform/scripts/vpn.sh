# ---- vpn.sh: UAT-VPN-01 -- WireGuard VPN server --------------------------
# Admins connect with WireGuard and can then reach every private address in
# the VPC. Client files: /root/wireguard-clients/<name>.conf (+ .png QR code).
# Add a person later:  sudo wg-add-client <name>

log "Installing WireGuard"
apt_get install -y wireguard wireguard-tools qrencode iptables

cat > /etc/sysctl.d/90-wireguard.conf <<SYSCTL
net.ipv4.ip_forward = 1
SYSCTL
sysctl --system >/dev/null

VPN_SERVER_IP="$(python3 -c "import ipaddress,sys; print(next(ipaddress.ip_network(sys.argv[1]).hosts()))" "${VPN_SUBNET}")"
VPN_PREFIX="${VPN_SUBNET#*/}"

umask 077
install -d -m 0700 /etc/wireguard /root/wireguard-clients
if [[ ! -f /etc/wireguard/wg0.conf ]]; then
    log "Creating the WireGuard server keys and wg0.conf"
    wg genkey > /etc/wireguard/server.key
    wg pubkey < /etc/wireguard/server.key > /etc/wireguard/server.pub
    cat > /etc/wireguard/wg0.conf <<WG
# WireGuard server (created on first boot). Peers are added by wg-add-client.
[Interface]
Address = ${VPN_SERVER_IP}/${VPN_PREFIX}
ListenPort = ${VPN_PORT}
PrivateKey = $(cat /etc/wireguard/server.key)
# VPN clients reach the VPC with this server's private address (NAT), so the
# other servers' firewalls see them as "inside the VPC".
PostUp = iptables -t nat -A POSTROUTING -s ${VPN_SUBNET} -o ${PRIVATE_IFACE} -j MASQUERADE; iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -m state --state RELATED,ESTABLISHED -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -s ${VPN_SUBNET} -o ${PRIVATE_IFACE} -j MASQUERADE; iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -m state --state RELATED,ESTABLISHED -j ACCEPT
WG
fi

# Settings the helper below needs later.
cat > /etc/wireguard/vpn.env <<ENV
VPN_SUBNET='${VPN_SUBNET}'
VPN_PORT='${VPN_PORT}'
VPC_CIDR='${VPC_CIDR}'
PUBLIC_IP='${PUBLIC_IP}'
ENV

cat > /usr/local/sbin/wg-add-client <<'HELPER'
#!/usr/bin/env bash
# Add a WireGuard client (one per person/device) and print its config file.
# Usage: sudo wg-add-client <name>
set -Eeuo pipefail
name="${1:?Usage: wg-add-client <name>}"
[[ "${name}" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "Use letters, digits, - or _ in the name." >&2; exit 1; }
. /etc/wireguard/vpn.env
dir=/root/wireguard-clients
conf="${dir}/${name}.conf"
umask 077
if [[ -f "${conf}" ]]; then
    echo "Client ${name} exists already: ${conf}"
else
    used="$(grep -ho 'AllowedIPs = [0-9.]*' /etc/wireguard/wg0.conf | awk '{print $3}'; grep -ho 'Address = [0-9.]*' /etc/wireguard/wg0.conf | awk '{print $3}')"
    addr="$(python3 - "${VPN_SUBNET}" "${used}" <<'PY'
import ipaddress, sys
used = set(sys.argv[2].split())
for host in ipaddress.ip_network(sys.argv[1]).hosts():
    if str(host) not in used:
        print(host); break
else:
    sys.exit("VPN subnet is full")
PY
)"
    key="$(wg genkey)"; pub="$(printf '%s' "${key}" | wg pubkey)"; psk="$(wg genpsk)"
    cat >> /etc/wireguard/wg0.conf <<PEER

# client: ${name}
[Peer]
PublicKey = ${pub}
PresharedKey = ${psk}
AllowedIPs = ${addr}/32
PEER
    cat > "${conf}" <<CLIENT
# WireGuard client "${name}" for the Odoo environment.
# Import this file in the WireGuard app (Windows/macOS/Linux/iOS/Android).
[Interface]
PrivateKey = ${key}
Address = ${addr}/32

[Peer]
PublicKey = $(cat /etc/wireguard/server.pub)
PresharedKey = ${psk}
Endpoint = ${PUBLIC_IP}:${VPN_PORT}
# Only the private networks go through the VPN; the rest of your internet
# traffic does not.
AllowedIPs = ${VPC_CIDR}, ${VPN_SUBNET}
PersistentKeepalive = 25
CLIENT
    qrencode -o "${dir}/${name}.png" < "${conf}" || true
    if systemctl is-active --quiet wg-quick@wg0; then
        wg syncconf wg0 <(wg-quick strip wg0)
    fi
    echo "Created ${conf}"
fi
HELPER
chmod 0755 /usr/local/sbin/wg-add-client

for client in ${VPN_CLIENTS}; do
    /usr/local/sbin/wg-add-client "${client}"
done

systemctl enable wg-quick@wg0
systemctl restart wg-quick@wg0
wg show

log "VPN ready. Client files: /root/wireguard-clients/"
touch /root/SETUP_DONE
