# ---- rancher.sh: UAT-RANCHER-01 -- Rancher server -------------------------
# Rancher runs on its own single-node k3s here, installed with the
# repository's scripts/install-nginx-ingress.sh and scripts/install-rancher.sh
# (copied to /opt/odoo-infra). It is reached over the VPN at
#   https://<this server's private IP>:30443
# and the UAT cluster is then imported into it (README, step 8).

REPO=/opt/odoo-infra
write_b64 "${B64_INSTALL_INGRESS}" "${REPO}/scripts/install-nginx-ingress.sh" 0755
write_b64 "${B64_INSTALL_RANCHER}" "${REPO}/scripts/install-rancher.sh" 0755
write_b64 "${B64_INGRESS_VALUES}"  "${REPO}/k8s/ingress/nginx-ingress-values.yaml"

log "Installing k3s ${K3S_CHANNEL} (single node, for Rancher)"
curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="${K3S_CHANNEL}" sh -s - server \
    --node-ip "${PRIVATE_IP}" --node-external-ip "${PUBLIC_IP}" \
    --flannel-iface "${PRIVATE_IFACE}" --tls-san "${PRIVATE_IP}" \
    --write-kubeconfig-mode 600 --disable traefik
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
for _ in $(seq 1 60); do kubectl get nodes >/dev/null 2>&1 && break; sleep 5; done
kubectl wait --for=condition=Ready node --all --timeout=300s

log "NGINX Ingress Controller (repository script)"
"${REPO}/scripts/install-nginx-ingress.sh"

log "Rancher (repository script; takes 5-10 minutes)"
PUBLIC_HOST="${PRIVATE_IP}" "${REPO}/scripts/install-rancher.sh"

log "Rancher ready: https://${PRIVATE_IP}:30443 (over the VPN)"
touch /root/SETUP_DONE
