# ---------------------------------------------------------------------------
# What "terraform apply" prints at the end. Show again any time with
#   terraform output
# Secret values are hidden; show one with e.g.
#   terraform output -raw harbor_admin_password
# ---------------------------------------------------------------------------

locals {
  vpn_ip  = digitalocean_droplet.vpn.ipv4_address
  lb_ip   = digitalocean_droplet.lb.ipv4_address
  lb_priv = digitalocean_droplet.lb.ipv4_address_private
  cp1     = digitalocean_droplet.control_plane_first.ipv4_address_private

  servers = merge(
    {
      "${digitalocean_droplet.vpn.name}" = { public = local.vpn_ip, private = digitalocean_droplet.vpn.ipv4_address_private, size = var.size_vpn }
      "${digitalocean_droplet.lb.name}"  = { public = local.lb_ip, private = local.lb_priv, size = var.size_lb }
    },
    { for d in local.control_planes : d.name => { public = d.ipv4_address, private = d.ipv4_address_private, size = d.size } },
    { for d in digitalocean_droplet.worker : d.name => { public = d.ipv4_address, private = d.ipv4_address_private, size = d.size } },
    { for d in [digitalocean_droplet.rancher, digitalocean_droplet.jenkins, digitalocean_droplet.harbor, digitalocean_droplet.backup] :
    d.name => { public = d.ipv4_address, private = d.ipv4_address_private, size = d.size } },
  )

  # Monthly list prices (USD) of the default sizes, for the estimate below.
  price = {
    "s-1vcpu-2gb"  = 12
    "s-2vcpu-4gb"  = 24
    "s-4vcpu-8gb"  = 48
    "g-8vcpu-32gb" = 252
  }
  droplet_cost = sum([for s in values(local.servers) : lookup(local.price, s.size, 0)])
  volume_cost  = 0.10 * (var.worker_volume_size * var.worker_count + var.harbor_volume_size + var.backup_volume_size)
}

output "servers" {
  description = "Every server with its public and private address."
  value       = local.servers
}

output "load_balancer_public_ip" {
  description = "Point your DNS records (odoo.<domain>, ...) at this address."
  value       = local.lb_ip
}

output "vpn_public_ip" {
  value = local.vpn_ip
}

output "estimated_monthly_cost_usd" {
  description = "List price of droplets + volumes (sizes not in the table count as 0). Bandwidth, snapshots and droplet backups are extra."
  value       = local.droplet_cost + local.volume_cost
}

output "harbor_admin_password" {
  value     = random_password.harbor_admin.result
  sensitive = true
}

output "k3s_token" {
  description = "Join token of the cluster (only needed to add nodes by hand)."
  value       = random_password.k3s_token.result
  sensitive   = true
}

output "next_steps" {
  description = "Commands for the README steps, with your addresses filled in."
  value       = <<-EOT

    1) Check that every server finished its setup (repeat until all say DONE):
       for ip in ${join(" ", [for s in values(local.servers) : s.private])}; do ssh -J root@${local.vpn_ip} -o StrictHostKeyChecking=accept-new root@$ip 'echo "$(hostname): $(test -f /root/SETUP_DONE && echo DONE || echo still running)"'; done

    2) Download your VPN file and import it in the WireGuard app:
       scp root@${local.vpn_ip}:/root/wireguard-clients/${var.vpn_clients[0]}.conf ./${local.env}-vpn.conf

    3) With the VPN connected, save a kubeconfig for kubectl (goes through the load balancer):
       ssh root@${local.cp1} "sed 's#server: https://127.0.0.1:6443#server: https://${local.lb_priv}:6443\n    tls-server-name: kubernetes#' /etc/rancher/k3s/k3s.yaml" > kubeconfig-${local.env}.yaml
       export KUBECONFIG=$PWD/kubeconfig-${local.env}.yaml && kubectl get nodes -o wide

    4) Log in to the first control-plane server to install Longhorn, the ingress and the apps:
       ssh root@${local.cp1}

    Web UIs (with the VPN connected):
       Rancher   https://${digitalocean_droplet.rancher.ipv4_address_private}:30443
       Jenkins   http://${digitalocean_droplet.jenkins.ipv4_address_private}:8080
       Harbor    http://${digitalocean_droplet.harbor.ipv4_address_private}   (admin / terraform output -raw harbor_admin_password)
       HAProxy   http://${local.lb_priv}:8404/stats
       Odoo      http://${local.lb_priv}:30080 (NodePort) or http://odoo.${local.lb_ip}.sslip.io once the ingress is set up

    Odoo image name for the Jenkinsfile (DOCKER_IMAGE):
       ${digitalocean_droplet.harbor.ipv4_address_private}/library/odoo18-custom-addons
  EOT
}
