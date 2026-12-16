#!/usr/bin/env bash
# Install (or upgrade) Longhorn, the storage system of the multi-node
# DigitalOcean cluster built by terraform/.
#
# Longhorn turns the block-storage volume of every worker (mounted at
# /var/lib/longhorn by the worker's setup) into Kubernetes volumes, and keeps
# a copy of each volume on several workers, so a pod can move to another
# worker and a worker can fail without losing data.
#
#   - Installs Helm if it is missing.
#   - Installs the chart longhorn/longhorn into namespace longhorn-system.
#   - Creates the StorageClass "longhorn" (LONGHORN_REPLICAS copies of each
#     volume, default 2) and makes it the default StorageClass instead of
#     k3s's local-path.
#
# Run it on a control-plane node (or anywhere kubectl reaches the cluster):
#   sudo ./scripts/install-longhorn.sh
# Pin a version with LONGHORN_CHART_VERSION (default: the latest chart).
set -Eeuo pipefail

cd "$(dirname "$0")/.."

LONGHORN_REPO="https://charts.longhorn.io"
LONGHORN_CHART_VERSION="${LONGHORN_CHART_VERSION:-}"
LONGHORN_REPLICAS="${LONGHORN_REPLICAS:-2}"
HELM_VERSION="${HELM_VERSION:-v3.22.2}"
NS="longhorn-system"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ ${EUID} -eq 0 ]] || die "Run as root (sudo)."

if [[ -z "${KUBECONFIG:-}" && -r /etc/rancher/k3s/k3s.yaml ]]; then
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
fi
kubectl cluster-info >/dev/null || die "kubectl cannot reach the cluster."

workers="$(kubectl get nodes --no-headers -l '!node-role.kubernetes.io/control-plane' 2>/dev/null | wc -l)"
(( workers >= 1 )) || die "No worker nodes have joined the cluster yet (kubectl get nodes)."
if (( workers < LONGHORN_REPLICAS )); then
    die "Only ${workers} worker(s); LONGHORN_REPLICAS=${LONGHORN_REPLICAS} needs at least that many."
fi

if ! command -v helm >/dev/null 2>&1; then
    log "Installing Helm ${HELM_VERSION}"
    arch="$(dpkg --print-architecture 2>/dev/null || uname -m)"
    case "${arch}" in
        amd64|x86_64) arch=amd64 ;;
        arm64|aarch64) arch=arm64 ;;
        *) die "Unsupported architecture ${arch}; install Helm by hand." ;;
    esac
    tmp="$(mktemp -d)"
    trap 'rm -rf "${tmp}"' EXIT
    tarball="helm-${HELM_VERSION}-linux-${arch}.tar.gz"
    curl -fsSL -o "${tmp}/${tarball}" "https://get.helm.sh/${tarball}"
    curl -fsSL -o "${tmp}/${tarball}.sha256sum" "https://get.helm.sh/${tarball}.sha256sum"
    (cd "${tmp}" && sha256sum -c "${tarball}.sha256sum")
    tar -xzf "${tmp}/${tarball}" -C "${tmp}"
    install -m 0755 "${tmp}/linux-${arch}/helm" /usr/local/bin/helm
fi

log "Longhorn ${LONGHORN_CHART_VERSION:-(latest chart)}"
helm repo add longhorn "${LONGHORN_REPO}" >/dev/null 2>&1 || true
helm repo update longhorn >/dev/null
version_args=()
[[ -n "${LONGHORN_CHART_VERSION}" ]] && version_args=(--version "${LONGHORN_CHART_VERSION}")
helm upgrade --install longhorn longhorn/longhorn "${version_args[@]}" \
    --namespace "${NS}" --create-namespace \
    --set persistence.defaultClass=true \
    --set persistence.defaultClassReplicaCount="${LONGHORN_REPLICAS}" \
    --set persistence.reclaimPolicy=Retain \
    --set defaultSettings.defaultReplicaCount="${LONGHORN_REPLICAS}" \
    --set defaultSettings.defaultDataPath=/var/lib/longhorn \
    --wait --timeout 15m

# Only one default StorageClass: Longhorn's, not k3s's local-path.
if kubectl get storageclass local-path >/dev/null 2>&1; then
    kubectl patch storageclass local-path \
        -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
fi

kubectl -n "${NS}" get pods
kubectl get storageclass

log "Done"
cat <<MSG

Longhorn is installed; the StorageClass "longhorn" keeps ${LONGHORN_REPLICAS} copies of every volume.
Its web UI is in Rancher (cluster -> Longhorn), or, from your computer over the VPN:
  kubectl -n ${NS} port-forward svc/longhorn-frontend 8000:80    # then open http://localhost:8000
Next: deploy the apps with STORAGE_CLASS=longhorn (see terraform/README.md).
MSG
