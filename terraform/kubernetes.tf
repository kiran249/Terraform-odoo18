# ---------------------------------------------------------------------------
# Kubernetes (sheet rows 3-8): a k3s cluster.
#   Control plane: 1-3 servers running the Kubernetes API and etcd. They are
#                  tainted, so apps never run there.
#   Workers:       run everything else. Each has a block-storage volume that
#                  Longhorn turns into replicated Kubernetes volumes.
# ---------------------------------------------------------------------------

# UAT-K8S-CP01: starts the cluster (--cluster-init).
resource "digitalocean_droplet" "control_plane_first" {
  name       = "${local.env}-k8s-cp01"
  region     = var.region
  size       = var.size_control_plane
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  tags       = concat([digitalocean_tag.all.id, digitalocean_tag.k8s.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    K3S_ROLE    = "server-init"
    K3S_TOKEN   = random_password.k3s_token.result
    K3S_CHANNEL = var.k3s_channel
    SERVER_IP   = ""
    HARBOR_IP   = digitalocean_droplet.harbor.ipv4_address_private
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/k3s-node.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

# UAT-K8S-CP02, CP03: join CP01.
resource "digitalocean_droplet" "control_plane_other" {
  count      = var.control_plane_count - 1
  name       = format("%s-k8s-cp%02d", local.env, count.index + 2)
  region     = var.region
  size       = var.size_control_plane
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  tags       = concat([digitalocean_tag.all.id, digitalocean_tag.k8s.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    K3S_ROLE    = "server"
    K3S_TOKEN   = random_password.k3s_token.result
    K3S_CHANNEL = var.k3s_channel
    SERVER_IP   = digitalocean_droplet.control_plane_first.ipv4_address_private
    HARBOR_IP   = digitalocean_droplet.harbor.ipv4_address_private
    # etcd adds members one at a time: CP03 waits 3 minutes longer than CP02.
    JOIN_DELAY = count.index * 180
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/k3s-node.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

locals {
  control_planes = concat([digitalocean_droplet.control_plane_first], digitalocean_droplet.control_plane_other)
}

# One block-storage volume per worker (sheet: 250 GiB each).
resource "digitalocean_volume" "worker" {
  count                   = var.worker_count
  name                    = format("%s-k8s-wk%02d-data", local.env, count.index + 1)
  region                  = var.region
  size                    = var.worker_volume_size
  initial_filesystem_type = "ext4"
  description             = "Longhorn storage of ${format("%s-k8s-wk%02d", local.env, count.index + 1)}"
  tags                    = concat([digitalocean_tag.all.id], var.tags)
}

# UAT-K8S-WK01..03
resource "digitalocean_droplet" "worker" {
  count      = var.worker_count
  name       = format("%s-k8s-wk%02d", local.env, count.index + 1)
  region     = var.region
  size       = var.size_worker
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  tags       = concat([digitalocean_tag.all.id, digitalocean_tag.k8s.id], var.tags)
  volume_ids = [digitalocean_volume.worker[count.index].id]

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    K3S_ROLE    = "agent"
    K3S_TOKEN   = random_password.k3s_token.result
    K3S_CHANNEL = var.k3s_channel
    SERVER_IP   = digitalocean_droplet.control_plane_first.ipv4_address_private
    HARBOR_IP   = digitalocean_droplet.harbor.ipv4_address_private
    VOLUME_NAME = digitalocean_volume.worker[count.index].name
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/k3s-node.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}
