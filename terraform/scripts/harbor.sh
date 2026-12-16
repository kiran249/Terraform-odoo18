# ---- harbor.sh: UAT-HARBOR-01 -- Harbor container registry ----------------
# Harbor (with the Trivy image scanner) runs with Docker Compose from
# /opt/harbor; images and its database live on the block-storage volume at
# /data. It serves plain HTTP on the private network only:
#   http://<this server's private IP>   (user admin, password: terraform output)

mount_volume "${VOLUME_NAME}" /data
install_docker

if [[ ! -f /opt/harbor/harbor.yml ]]; then
    version="${HARBOR_VERSION}"
    if [[ "${version}" == "latest" ]]; then
        version="$(curl -fsSL https://api.github.com/repos/goharbor/harbor/releases/latest | jq -r .tag_name)"
    fi
    [[ "${version}" == v* ]] || die "Could not work out the Harbor version (got '${version}'); set harbor_version."
    log "Downloading Harbor ${version}"
    curl -fsSL -o /tmp/harbor.tgz \
        "https://github.com/goharbor/harbor/releases/download/${version}/harbor-online-installer-${version}.tgz"
    tar -xzf /tmp/harbor.tgz -C /opt
    rm -f /tmp/harbor.tgz

    log "Configuring Harbor"
    cd /opt/harbor
    # Drop the https: block (no certificate inside the private network).
    awk '/^https:/ {skip=1; next} skip && /^[^ #]/ {skip=0} !skip' harbor.yml.tmpl > harbor.yml
    sed -i \
        -e "s|^hostname: .*|hostname: ${PRIVATE_IP}|" \
        -e "s|^harbor_admin_password: .*|harbor_admin_password: ${HARBOR_ADMIN_PASSWORD}|" \
        -e "s|^data_volume: .*|data_volume: /data|" \
        -e "/^database:/,/^[^ #]/ s|^  password: .*|  password: ${HARBOR_DB_PASSWORD}|" \
        harbor.yml
    chmod 600 harbor.yml
fi

cd /opt/harbor
log "Installing Harbor (pulls its images; a few minutes)"
./install.sh --with-trivy

for _ in $(seq 1 60); do
    curl -fsS "http://${PRIVATE_IP}/api/v2.0/ping" >/dev/null 2>&1 && break
    sleep 5
done
curl -fsS "http://${PRIVATE_IP}/api/v2.0/ping"; echo

log "Harbor ready: http://${PRIVATE_IP} (over the VPN). Push images to ${PRIVATE_IP}/library/<name>."
touch /root/SETUP_DONE
