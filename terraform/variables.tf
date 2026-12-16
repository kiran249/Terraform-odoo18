# ---------------------------------------------------------------------------
# Settings. Change them in terraform.tfvars (copy terraform.tfvars.example),
# not here. Every default matches the sheet
# "Odoo UAT - 50 Concurrent Connections".
# ---------------------------------------------------------------------------

variable "environment" {
  description = "Short environment name; the first part of every resource name (uat-k8s-cp01, ...)."
  type        = string
  default     = "uat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,10}$", var.environment))
    error_message = "Use 2-11 lowercase letters, digits or '-', starting with a letter."
  }
}

variable "region" {
  description = "DigitalOcean region (data centre), e.g. blr1 (Bangalore), sgp1, fra1, ams3, lon1, nyc3, sfo3, tor1, syd1."
  type        = string
  default     = "blr1"
}

variable "image" {
  description = "Operating system of every droplet."
  type        = string
  default     = "ubuntu-24-04-x64"
}

variable "vpc_cidr" {
  description = "Private network range of the VPC. Must not overlap another VPC of your account in this region, nor your home/office network."
  type        = string
  default     = "10.20.0.0/16"
}

# ---------------------------------------------------------------- access ---

variable "admin_ssh_cidrs" {
  description = "Public IP ranges allowed to SSH to the VPN server (your own IP as x.x.x.x/32). Every other server is only reachable over the VPN."
  type        = list(string)

  validation {
    condition     = length(var.admin_ssh_cidrs) > 0 && alltrue([for c in var.admin_ssh_cidrs : can(cidrhost(c, 0))])
    error_message = "Give at least one range like \"203.0.113.10/32\". Find your IP with: curl -4 ifconfig.me"
  }
}

variable "ssh_public_key_path" {
  description = "Your SSH public key; it is uploaded to DigitalOcean and put on every droplet. Ignored when ssh_key_fingerprints is set."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ssh_key_fingerprints" {
  description = "Use SSH keys that are already in your DigitalOcean account (Settings -> Security) instead of uploading ssh_public_key_path."
  type        = list(string)
  default     = []
}

variable "vpn_port" {
  description = "UDP port of the WireGuard VPN."
  type        = number
  default     = 51820
}

variable "vpn_subnet" {
  description = "Addresses given to VPN clients. Must not overlap vpc_cidr."
  type        = string
  default     = "10.99.0.0/24"
}

variable "vpn_clients" {
  description = "One WireGuard client file is made per name (one per person/device). Add more later with wg-add-client on the VPN server."
  type        = list(string)
  default     = ["admin"]
}

# ------------------------------------------------------------ kubernetes ---

variable "control_plane_count" {
  description = "Kubernetes control-plane servers. 3 (recommended) survives the loss of one; the sheet marks the 3rd as optional, but with 2 the cluster stops when either one fails (etcd needs a majority), so 2 is no safer than 1."
  type        = number
  default     = 3

  validation {
    condition     = contains([1, 2, 3], var.control_plane_count)
    error_message = "control_plane_count must be 1, 2 or 3."
  }
}

variable "worker_count" {
  description = "Kubernetes worker servers (run Odoo, PostgreSQL, ...)."
  type        = number
  default     = 3

  validation {
    condition     = var.worker_count >= 2
    error_message = "Use at least 2 workers (Longhorn keeps 2 copies of every volume)."
  }
}

variable "k3s_channel" {
  description = "k3s (Kubernetes) release line for the cluster and the Rancher server, e.g. v1.34. Must be one Rancher supports (Rancher's support matrix)."
  type        = string
  default     = "v1.34"
}

# ------------------------------------------------------------------ sizes ---
# Droplet sizes ("slugs"). List them with: doctl compute size list

variable "size_vpn" {
  description = "UAT-VPN-01: Basic Regular 1 vCPU / 2 GiB / 50 GiB ($12)."
  type        = string
  default     = "s-1vcpu-2gb"
}

variable "size_lb" {
  description = "UAT-LB-01: Basic Regular 2 vCPU / 4 GiB / 80 GiB ($24)."
  type        = string
  default     = "s-2vcpu-4gb"
}

variable "size_control_plane" {
  description = "UAT-K8S-CP0x: Basic Regular 2 vCPU / 4 GiB / 80 GiB ($24 each)."
  type        = string
  default     = "s-2vcpu-4gb"
}

variable "size_worker" {
  description = "UAT-K8S-WK0x: General Purpose 8 vCPU / 32 GiB / 100 GiB ($252 each, + volume)."
  type        = string
  default     = "g-8vcpu-32gb"
}

variable "size_rancher" {
  description = "UAT-RANCHER-01: Basic Regular 4 vCPU / 8 GiB / 160 GiB ($48)."
  type        = string
  default     = "s-4vcpu-8gb"
}

variable "size_jenkins" {
  description = "UAT-JENKINS-01: Basic Regular 4 vCPU / 8 GiB / 160 GiB ($48)."
  type        = string
  default     = "s-4vcpu-8gb"
}

variable "size_harbor" {
  description = "UAT-HARBOR-01: Basic Regular 2 vCPU / 4 GiB / 80 GiB ($24, + volume)."
  type        = string
  default     = "s-2vcpu-4gb"
}

variable "size_backup" {
  description = "UAT-BACKUP-01: Basic Regular 2 vCPU / 4 GiB / 80 GiB ($24, + volume)."
  type        = string
  default     = "s-2vcpu-4gb"
}

# ---------------------------------------------------- block storage (GiB) ---

variable "worker_volume_size" {
  description = "Block storage per worker, used by Longhorn for all Kubernetes volumes ($0.10/GiB/month)."
  type        = number
  default     = 250
}

variable "harbor_volume_size" {
  description = "Block storage of the Harbor registry (container images)."
  type        = number
  default     = 250
}

variable "backup_volume_size" {
  description = "Block storage of the backup server."
  type        = number
  default     = 500
}

# --------------------------------------------------------------- services ---

variable "harbor_version" {
  description = "Harbor release to install, e.g. v2.13.1, or \"latest\"."
  type        = string
  default     = "latest"
}

variable "backup_databases" {
  description = "Odoo databases the backup server saves every night."
  type        = list(string)
  default     = ["ifmis-demo-test"]
}

variable "backup_retention_days" {
  description = "Nightly backups older than this are deleted."
  type        = number
  default     = 14
}

variable "backup_hour_utc" {
  description = "Hour (0-23, UTC) of the nightly backup."
  type        = number
  default     = 20
}

variable "droplet_backups" {
  description = "DigitalOcean's own weekly droplet backups (+20% of the droplet price) for Jenkins, Harbor, Rancher and the VPN."
  type        = bool
  default     = false
}

variable "create_project" {
  description = "Group everything in a DigitalOcean project named <environment>-odoo."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Extra tags put on every droplet and volume."
  type        = list(string)
  default     = []
}
