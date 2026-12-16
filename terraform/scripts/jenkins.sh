# ---- jenkins.sh: UAT-JENKINS-01 -- Jenkins + Docker + kubectl -------------
# Uses the repository's scripts/setup-ubuntu-server.sh with k3s and the
# ingress switched off (the cluster lives on its own servers), then adds
# kubectl and lets Docker push to Harbor over the private network.

# Harbor speaks plain HTTP inside the VPC: allow that for Docker.
install -d /etc/docker
cat > /etc/docker/daemon.json <<JSON
{
  "insecure-registries": ["${HARBOR_IP}"],
  "log-driver": "json-file",
  "log-opts": { "max-size": "50m", "max-file": "3" }
}
JSON

REPO=/opt/odoo-infra
write_b64 "${B64_SETUP_UBUNTU}" "${REPO}/scripts/setup-ubuntu-server.sh" 0755

log "Docker + Jenkins (repository script setup-ubuntu-server.sh)"
INSTALL_K3S=0 INSTALL_INGRESS=0 "${REPO}/scripts/setup-ubuntu-server.sh"
systemctl restart docker

install_kubectl
# Harbor's address, for the Jenkinsfile's DOCKER_IMAGE (README, step 9).
echo "${HARBOR_IP}" > /root/harbor-address.txt

log "Jenkins ready: http://${PRIVATE_IP}:8080 (over the VPN)"
touch /root/SETUP_DONE
