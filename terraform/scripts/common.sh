# ---- common.sh: shared by every droplet's first-boot setup script --------
# The lines above this one (written by Terraform) set this server's settings.
set -Eeuo pipefail
exec > >(tee -a /var/log/odoo-infra-setup.log) 2>&1
export DEBIAN_FRONTEND=noninteractive

log() { printf '\n==> [%s] %s\n' "$(date '+%F %T')" "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
trap 'printf "\nSETUP FAILED at line %s (see above). Fix the cause, then re-run: sudo bash /var/lib/cloud/instance/user-data.txt\n" "${LINENO}" >&2' ERR

# DigitalOcean's metadata service tells a droplet its own addresses.
metadata() { curl -fsS --retry 10 --retry-delay 3 "http://169.254.169.254/metadata/v1/$1"; }
PRIVATE_IP="$(metadata interfaces/private/0/ipv4/address)"
PUBLIC_IP="$(metadata interfaces/public/0/ipv4/address)"
# Network interface of the VPC (normally eth1).
PRIVATE_IFACE="$(ip -o -4 addr show | awk -v ip="${PRIVATE_IP}" '$4 ~ "^"ip"/" {print $2; exit}')"
[[ -n "${PRIVATE_IFACE}" ]] || die "No network interface has the private IP ${PRIVATE_IP}."

# apt, retried while another apt (unattended-upgrades on first boot) runs.
apt_get() {
    local i
    for i in $(seq 1 40); do
        apt-get -o DPkg::Lock::Timeout=60 "$@" && return 0
        log "apt-get $* failed (attempt ${i}); retrying in 15s"
        sleep 15
    done
    return 1
}

# Mount the DigitalOcean volume named $1 at $2 (and on every boot).
mount_volume() {
    local name="$1" mountpoint="$2" dev current
    dev="/dev/disk/by-id/scsi-0DO_Volume_${name}"
    for _ in $(seq 1 60); do [[ -e "${dev}" ]] && break; sleep 5; done
    [[ -e "${dev}" ]] || die "Volume ${name} is not attached (${dev} missing)."
    blkid "${dev}" >/dev/null 2>&1 || mkfs.ext4 -F "${dev}"
    # DigitalOcean may have mounted it under /mnt already: move it.
    current="$(findmnt -n -o TARGET --source "$(readlink -f "${dev}")" | head -n 1 || true)"
    if [[ -n "${current}" && "${current}" != "${mountpoint}" ]]; then
        umount "${current}"
    fi
    sed -i "\|${dev}|d" /etc/fstab
    echo "${dev} ${mountpoint} ext4 defaults,nofail,discard,noatime 0 2" >> /etc/fstab
    mkdir -p "${mountpoint}"
    systemctl daemon-reload
    mountpoint -q "${mountpoint}" || mount "${mountpoint}"
    log "Volume ${name} mounted at ${mountpoint} ($(df -h --output=size "${mountpoint}" | tail -n 1 | tr -d ' '))"
}

# Write Base64 text $1 to file $2 (mode $3).
write_b64() { install -d "$(dirname "$2")"; printf '%s' "$1" | base64 -d > "$2"; chmod "${3:-0644}" "$2"; }

install_docker() {
    if ! command -v docker >/dev/null 2>&1; then
        log "Installing Docker Engine"
        install -m 0755 -d /etc/apt/keyrings
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
        chmod a+r /etc/apt/keyrings/docker.asc
        . /etc/os-release
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
            > /etc/apt/sources.list.d/docker.list
        apt_get update -y
        apt_get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    fi
    systemctl enable --now docker
}

# kubectl matching the cluster's release line (K3S_CHANNEL, e.g. v1.34).
install_kubectl() {
    local version
    command -v kubectl >/dev/null 2>&1 && return 0
    log "Installing kubectl (${K3S_CHANNEL})"
    version="$(curl -fsSL "https://dl.k8s.io/release/stable-${K3S_CHANNEL#v}.txt")"
    curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${version}/bin/linux/amd64/kubectl"
    chmod 0755 /usr/local/bin/kubectl
}

log "First-boot setup of $(hostname): private ${PRIVATE_IP} (${PRIVATE_IFACE}), public ${PUBLIC_IP}"
apt_get update -y
apt_get install -y ca-certificates curl gnupg jq git python3 openssl
timedatectl set-timezone UTC || true
# ---- end of common.sh; the role script follows ----------------------------
