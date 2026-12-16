# ---- backup.sh: UAT-BACKUP-01 -- nightly Odoo backups ---------------------
# Every night (BACKUP_HOUR_UTC) /usr/local/sbin/odoo-backup saves, for each
# database in BACKUP_DATABASES, a pg_dump and the filestore, using the
# repository's ci/backup-db.sh and ci/backup-filestore.sh, into
#   /backup/odoo/<date>/
# and deletes folders older than BACKUP_RETENTION_DAYS days.
# It needs a kubeconfig at /root/.kube/config (README, step 10).

mount_volume "${VOLUME_NAME}" /backup
install_kubectl

REPO=/opt/odoo-infra
write_b64 "${B64_CI_LIB}"              "${REPO}/ci/lib.sh"
write_b64 "${B64_CI_BACKUP_DB}"        "${REPO}/ci/backup-db.sh" 0755
write_b64 "${B64_CI_BACKUP_FILESTORE}" "${REPO}/ci/backup-filestore.sh" 0755
install -d -m 0700 /root/.kube /backup/odoo

cat > /usr/local/sbin/odoo-backup <<SCRIPT
#!/usr/bin/env bash
# Back up the Odoo databases and filestores of the cluster (runs nightly from cron).
# Run by hand any time:  sudo odoo-backup
set -Eeuo pipefail
export KUBECONFIG=/root/.kube/config
[[ -s "\${KUBECONFIG}" ]] || { echo "No kubeconfig at \${KUBECONFIG} yet (README, step 10)." >&2; exit 1; }
dir="/backup/odoo/\$(date -u '+%Y-%m-%d_%H%M')"
mkdir -p "\${dir}"
cd "\${dir}"
status=0
for db in ${BACKUP_DATABASES}; do
    echo "=== \${db}"
    export K8S_NAMESPACE=odoo18 DB_SERVICE=postgres DB_SECRET=odoo-db-secret DB_NAME="\${db}" BUILD_NUMBER="nightly-\${db}"
    ${REPO}/ci/backup-db.sh        || status=1
    ${REPO}/ci/backup-filestore.sh || status=1
done
ls -la "\${dir}/backups" 2>/dev/null || true
find /backup/odoo -mindepth 1 -maxdepth 1 -type d -mtime +${BACKUP_RETENTION_DAYS} -print -exec rm -rf {} +
df -h /backup
exit "\${status}"
SCRIPT
chmod 0755 /usr/local/sbin/odoo-backup

cat > /etc/cron.d/odoo-backup <<CRON
# Nightly Odoo backup (UTC). Log: /var/log/odoo-backup.log
0 ${BACKUP_HOUR_UTC} * * * root /usr/local/sbin/odoo-backup >> /var/log/odoo-backup.log 2>&1
CRON

log "Backup server ready. Copy a kubeconfig to /root/.kube/config, then test with: sudo odoo-backup"
touch /root/SETUP_DONE
