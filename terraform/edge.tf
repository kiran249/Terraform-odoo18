# ---------------------------------------------------------------------------
# Edge layer (sheet rows 1-2): the two servers reachable from the internet.
# ---------------------------------------------------------------------------

# UAT-VPN-01: WireGuard VPN + SSH jump host. Admins connect to the VPN to
# reach every private address (servers, Rancher, Jenkins, Harbor, ...).
resource "digitalocean_droplet" "vpn" {
  name       = "${local.env}-vpn-01"
  region     = var.region
  size       = var.size_vpn
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  backups    = var.droplet_backups
  tags       = concat([digitalocean_tag.all.id, digitalocean_tag.vpn.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    VPN_PORT    = var.vpn_port
    VPN_SUBNET  = var.vpn_subnet
    VPN_CLIENTS = join(" ", var.vpn_clients)
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/vpn.sh")]))

  # The setup script runs only on the first boot; editing it later must not
  # rebuild (= wipe) the server. See README, "Changing things later".
  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}

# UAT-LB-01: HAProxy. Sends web traffic (80/443) to the NGINX Ingress
# Controller on the workers, and the Kubernetes API (6443, private only) to
# the control-plane servers.
resource "digitalocean_droplet" "lb" {
  name       = "${local.env}-lb-01"
  region     = var.region
  size       = var.size_lb
  image      = var.image
  vpc_uuid   = digitalocean_vpc.main.id
  ssh_keys   = local.ssh_keys
  monitoring = true
  tags       = concat([digitalocean_tag.all.id, digitalocean_tag.lb.id], var.tags)

  user_data = join("\n", concat([local.ud_head], [for k, v in merge(local.common_vars, {
    WORKER_IPS        = join(" ", digitalocean_droplet.worker[*].ipv4_address_private)
    CONTROL_PLANE_IPS = join(" ", [for d in local.control_planes : d.ipv4_address_private])
    NODE_PORTS        = join(" ", values(local.node_ports))
  }) : "${k}='${v}'"], [local.common_sh, file("${path.module}/scripts/lb.sh")]))

  lifecycle {
    ignore_changes = [user_data, image, ssh_keys]
  }
}
