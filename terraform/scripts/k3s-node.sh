# ---- k3s-node.sh: Kubernetes nodes (UAT-K8S-CP0x and UAT-K8S-WK0x) -------
# K3S_ROLE: server-init (CP01, starts the cluster), server (CP02/CP03, join
# it) or agent (workers). All cluster traffic uses the private network.

# Harbor (the private registry) speaks plain HTTP inside the VPC; tell k3s's
# containerd to pull from it that way.
install -d /etc/rancher/k3s
cat > /etc/rancher/k3s/registries.yaml <<REG
mirrors:
  "${HARBOR_IP}":
    endpoint:
      - "http://${HARBOR_IP}"
REG

flags=(
    --node-ip "${PRIVATE_IP}"
    --node-external-ip "${PUBLIC_IP}"
    --flannel-iface "${PRIVATE_IFACE}"
)

if [[ "${K3S_ROLE}" == "agent" ]]; then
    log "Preparing the worker for Longhorn (iSCSI, NFS) and its storage volume"
    apt_get install -y open-iscsi nfs-common
    systemctl enable --now iscsid
    # multipathd would grab Longhorn's disks; keep it away from sd* devices.
    if [[ -d /etc/multipath ]] || command -v multipathd >/dev/null 2>&1; then
        cat > /etc/multipath.conf <<MP
blacklist {
    devnode "^sd[a-z0-9]+"
}
MP
        systemctl restart multipathd 2>/dev/null || true
    fi
    mount_volume "${VOLUME_NAME}" /var/lib/longhorn
else
    flags+=(
        --advertise-address "${PRIVATE_IP}"
        --tls-san "${PRIVATE_IP}"
        --write-kubeconfig-mode 600
        # The repository's NGINX Ingress Controller replaces k3s's Traefik.
        --disable traefik
        # Apps run on the workers only.
        --node-taint "CriticalAddonsOnly=true:NoExecute"
        --etcd-snapshot-schedule-cron "0 */6 * * *"
        --etcd-snapshot-retention 28
    )
    [[ "${K3S_ROLE}" == "server-init" ]] && flags+=(--cluster-init)
fi

if [[ -n "${SERVER_IP}" ]]; then
    log "Waiting for the first control-plane server ${SERVER_IP}:6443"
    for i in $(seq 1 180); do
        curl -ksS -o /dev/null --max-time 5 "https://${SERVER_IP}:6443/ping" && break
        (( i == 180 )) && die "The Kubernetes API on ${SERVER_IP} did not come up in 30 minutes."
        sleep 10
    done
    if [[ "${JOIN_DELAY:-0}" != "0" ]]; then
        log "Waiting ${JOIN_DELAY}s more, so control-plane servers join one at a time"
        sleep "${JOIN_DELAY}"
    fi
    flags+=(--server "https://${SERVER_IP}:6443")
fi

if [[ "${K3S_ROLE}" == "agent" ]]; then k3s_cmd=agent; else k3s_cmd=server; fi
log "Installing k3s ${K3S_CHANNEL} (${k3s_cmd})"
curl -sfL https://get.k3s.io \
    | INSTALL_K3S_CHANNEL="${K3S_CHANNEL}" K3S_TOKEN="${K3S_TOKEN}" sh -s - "${k3s_cmd}" "${flags[@]}"

if [[ "${K3S_ROLE}" != "agent" ]]; then
    for _ in $(seq 1 60); do
        k3s kubectl get nodes >/dev/null 2>&1 && break
        sleep 5
    done
    k3s kubectl get nodes -o wide || true
fi

log "k3s ${k3s_cmd} ready on $(hostname)"
touch /root/SETUP_DONE
