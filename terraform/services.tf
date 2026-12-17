# ---------------------------------------------------------------------------
# Supporting servers (sheet rows 9-12). None is reachable from the internet;
# use them over the VPN.
# ---------------------------------------------------------------------------

# UAT-RANCHER-01: Rancher, the web GUI to manage the Kubernetes cluster.
# Runs on its own single-node k3s, installed with the repository's
# scripts/install-nginx-ingress.sh and scripts/install-rancher.sh.
resource "digitalocean_droplet" "rancher" {
  name       = "${local.env}-rancher-01"
  region     = var.region
  size       = var.size_rancher
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  backups    = var.droplet_backups
  tags       = concat([digitalocean_tag.all.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    K3S_CHANNEL         = var.k3s_channel
    B64_INSTALL_INGRESS = local.repo_file.install_ingress
    B64_INSTALL_RANCHER = local.repo_file.install_rancher
    B64_INGRESS_VALUES  = local.repo_file.ingress_values
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/rancher.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

# UAT-JENKINS-01: Jenkins + Docker (repository script setup-ubuntu-server.sh,
# without k3s) + kubectl. Builds the Odoo image, pushes it to Harbor, and
# installs/upgrades modules in the cluster (the repository's Jenkinsfile).
resource "digitalocean_droplet" "jenkins" {
  name       = "${local.env}-jenkins-01"
  region     = var.region
  size       = var.size_jenkins
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  backups    = var.droplet_backups
  tags       = concat([digitalocean_tag.all.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    HARBOR_IP        = digitalocean_droplet.harbor.ipv4_address_private
    K3S_CHANNEL      = var.k3s_channel
    B64_SETUP_UBUNTU = local.repo_file.setup_ubuntu_server
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/jenkins.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

# UAT-HARBOR-01: private container registry for the Odoo images.
resource "digitalocean_volume" "harbor" {
  name                    = "${local.env}-harbor-01-data"
  region                  = var.region
  size                    = var.harbor_volume_size
  initial_filesystem_type = "ext4"
  description             = "Harbor registry data"
  tags                    = concat([digitalocean_tag.all.id], var.tags)
}

resource "digitalocean_droplet" "harbor" {
  name       = "${local.env}-harbor-01"
  region     = var.region
  size       = var.size_harbor
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  backups    = var.droplet_backups
  tags       = concat([digitalocean_tag.all.id], var.tags)
  volume_ids = [digitalocean_volume.harbor.id]

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    VOLUME_NAME           = digitalocean_volume.harbor.name
    HARBOR_VERSION        = var.harbor_version
    HARBOR_ADMIN_PASSWORD = random_password.harbor_admin.result
    HARBOR_DB_PASSWORD    = random_password.harbor_db.result
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/harbor.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

# UAT-BACKUP-01: nightly database + filestore backups on a 500 GiB volume,
# taken with the repository's ci/backup-db.sh and ci/backup-filestore.sh.
resource "digitalocean_volume" "backup" {
  name                    = "${local.env}-backup-01-data"
  region                  = var.region
  size                    = var.backup_volume_size
  initial_filesystem_type = "ext4"
  description             = "Odoo backups"
  tags                    = concat([digitalocean_tag.all.id], var.tags)
}

resource "digitalocean_droplet" "backup" {
  name       = "${local.env}-backup-01"
  region     = var.region
  size       = var.size_backup
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  tags       = concat([digitalocean_tag.all.id], var.tags)
  volume_ids = [digitalocean_volume.backup.id]

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    VOLUME_NAME             = digitalocean_volume.backup.name
    K3S_CHANNEL             = var.k3s_channel
    BACKUP_DATABASES        = join(" ", var.backup_databases)
    BACKUP_RETENTION_DAYS   = var.backup_retention_days
    BACKUP_HOUR_UTC         = var.backup_hour_utc
    B64_CI_LIB              = local.repo_file.ci_lib
    B64_CI_BACKUP_DB        = local.repo_file.ci_backup_db
    B64_CI_BACKUP_FILESTORE = local.repo_file.ci_backup_filestore
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/backup.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}
