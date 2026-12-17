# ---------------------------------------------------------------------------
# DigitalOcean Cloud Firewalls. Anything not allowed here is blocked, on the
# public AND the private interface. Rules apply by droplet tag.
#
#   From the internet:  VPN server  UDP 51820 (WireGuard)
#                                   TCP 22 (SSH) only from admin_ssh_cidrs
#                       LB          TCP 80, 443 (the websites)
#   Inside the VPC:     everything, between all servers. VPN users count as
#                       "inside": the VPN server forwards their traffic with
#                       its own private address.
# ---------------------------------------------------------------------------

resource "digitalocean_firewall" "internal" {
  name = "${local.env}-odoo-internal"
  tags = [digitalocean_tag.all.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "1-65535"
    source_addresses = [var.vpc_cidr]
  }
  inbound_rule {
    protocol         = "udp"
    port_range       = "1-65535"
    source_addresses = [var.vpc_cidr]
  }
  inbound_rule {
    protocol         = "icmp"
    source_addresses = [var.vpc_cidr]
  }

  # Servers may reach the internet (updates, images, GitHub, ...).
  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

resource "digitalocean_firewall" "vpn" {
  name = "${local.env}-odoo-vpn"
  tags = [digitalocean_tag.vpn.id]

  inbound_rule {
    protocol         = "udp"
    port_range       = tostring(var.vpn_port)
    source_addresses = ["0.0.0.0/0", "::/0"]
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = var.admin_ssh_cidrs
  }
}

resource "digitalocean_firewall" "lb" {
  name = "${local.env}-odoo-lb"
  tags = [digitalocean_tag.lb.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "80"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }
}
