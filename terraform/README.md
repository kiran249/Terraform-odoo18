# Odoo 18 UAT on DigitalOcean with Terraform

This folder builds the infrastructure of the sheet
**"Odoo UAT – 50 Concurrent Connections"** on DigitalOcean: **12 droplets
(servers), 5 block-storage volumes, a private network and firewalls**, about
**$1,158 a month**. Then it installs Kubernetes and the rest of the
repository on them: Odoo, PostgreSQL, Jenkins and the other apps.

It is written for **beginners**. Do the steps in order and copy the commands
as they are. Each step says what it does, how to check that it worked, and
what to do when it did not.

> The [main README](../README.md) runs the same apps on **one** server. This
> guide uses the same scripts (`scripts/`, `k8s/`, `ci/`, `Jenkinsfile`) on
> several servers.

---

## Contents

1. [What you get](#1-what-you-get)
2. [Words used in this guide](#2-words-used-in-this-guide)
3. [Before you start: accounts and tools](#3-before-you-start-accounts-and-tools)
4. [Step 1: Get the code](#step-1-get-the-code)
5. [Step 2: Create an SSH key](#step-2-create-an-ssh-key)
6. [Step 3: Create a DigitalOcean API token](#step-3-create-a-digitalocean-api-token)
7. [Step 4: Fill in your settings](#step-4-fill-in-your-settings)
8. [Step 5: Create the servers (terraform apply)](#step-5-create-the-servers-terraform-apply)
9. [Step 6: Wait for every server to finish its setup](#step-6-wait-for-every-server-to-finish-its-setup)
10. [Step 7: Connect to the VPN](#step-7-connect-to-the-vpn)
11. [Step 8: Check the Kubernetes cluster](#step-8-check-the-kubernetes-cluster)
12. [Step 9: Install storage (Longhorn) and the web entrance (NGINX Ingress)](#step-9-install-storage-longhorn-and-the-web-entrance-nginx-ingress)
13. [Step 10: Deploy Odoo and the other apps](#step-10-deploy-odoo-and-the-other-apps)
14. [Step 11: Open Odoo](#step-11-open-odoo)
15. [Step 12: Your own domain and HTTPS](#step-12-your-own-domain-and-https)
16. [Step 13: Harbor (image registry)](#step-13-harbor-image-registry)
17. [Step 14: Jenkins (build and deploy your modules)](#step-14-jenkins-build-and-deploy-your-modules)
18. [Step 15: Rancher (web GUI for the cluster)](#step-15-rancher-web-gui-for-the-cluster)
19. [Step 16: Backups](#step-16-backups)
20. [Sizing for 50 concurrent users](#sizing-for-50-concurrent-users)
21. [Changing things later](#changing-things-later)
22. [Security notes](#security-notes)
23. [Troubleshooting](#troubleshooting)
24. [Destroying everything](#destroying-everything)
25. [Files in this folder](#files-in-this-folder)

---

## 1. What you get

### The servers (from the sheet)

| # | Layer | Name in the sheet | Droplet name | Type | vCPU | RAM | SSD | Volume | $/month |
|---|-------|-------------------|--------------|------|------|-----|-----|--------|---------|
| 1 | Edge – VPN | UAT-VPN-01 | `uat-vpn-01` | Basic Regular `s-1vcpu-2gb` | 1 | 2 GiB | 50 GiB | – | 12 |
| 2 | Edge – Load Balancer | UAT-LB-01 | `uat-lb-01` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | – | 24 |
| 3 | Kubernetes control plane | UAT-K8S-CP01 | `uat-k8s-cp01` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | – | 24 |
| 4 | Kubernetes control plane | UAT-K8S-CP02 | `uat-k8s-cp02` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | – | 24 |
| 5 | Kubernetes control plane | UAT-K8S-CP03 (optional) | `uat-k8s-cp03` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | – | 24 |
| 6 | Kubernetes worker | UAT-K8S-WK01 | `uat-k8s-wk01` | General Purpose `g-8vcpu-32gb` | 8 | 32 GiB | 100 GiB | 250 GiB | 277 |
| 7 | Kubernetes worker | UAT-K8S-WK02 | `uat-k8s-wk02` | General Purpose `g-8vcpu-32gb` | 8 | 32 GiB | 100 GiB | 250 GiB | 277 |
| 8 | Kubernetes worker | UAT-K8S-WK03 | `uat-k8s-wk03` | General Purpose `g-8vcpu-32gb` | 8 | 32 GiB | 100 GiB | 250 GiB | 277 |
| 9 | Rancher | UAT-RANCHER-01 | `uat-rancher-01` | Basic Regular `s-4vcpu-8gb` | 4 | 8 GiB | 160 GiB | – | 48 |
| 10 | Jenkins | UAT-JENKINS-01 | `uat-jenkins-01` | Basic Regular `s-4vcpu-8gb` | 4 | 8 GiB | 160 GiB | – | 48 |
| 11 | Harbor registry | UAT-HARBOR-01 | `uat-harbor-01` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | 250 GiB | 49 |
| 12 | Backup | UAT-BACKUP-01 | `uat-backup-01` | Basic Regular `s-2vcpu-4gb` | 2 | 4 GiB | 80 GiB | 500 GiB | 74 |
| | **Total** | | **12 droplets** | | **45** | **138 GiB** | **1150 GiB** | **1500 GiB** | **1158** |

Names are lowercase because Kubernetes node names must be lowercase. The
prefix `uat` comes from the setting `environment`. Prices are DigitalOcean's
list prices (volumes $0.10 per GiB a month). Bandwidth above the included
allowance, snapshots and droplet backups cost extra. After `terraform apply`,
`terraform output estimated_monthly_cost_usd` shows the estimate for your
settings.

### How they fit together

```
                         INTERNET
             │                                │
   UDP 51820 │ (WireGuard)          TCP 80/443 │ (websites)
             ▼                                ▼
     ┌──────────────┐                 ┌──────────────┐
     │  uat-vpn-01  │                 │  uat-lb-01   │  HAProxy
     │  WireGuard + │                 │  80/443  ──────────────┐
     │  SSH jump    │                 │  6443 (API, private) ──┼──┐
     └──────┬───────┘                 └──────────────┘         │  │
            │ VPN users reach every private address            │  │
 ═══════════╪════════════ VPC (private network 10.20.0.0/16) ══╪══╪═════════
            │                                                  │  │
            │   Kubernetes cluster (k3s)                       │  │
            │   ┌──────────────────────────────────────────┐   │  │
            │   │ uat-k8s-cp01  cp02  cp03  (control plane, ◄──┼──┘
            │   │                            etcd; no apps)│   │
            │   │ uat-k8s-wk01  wk02  wk03  (workers)      ◄───┘
            │   │   NGINX Ingress → Odoo, PostgreSQL + replica,
            │   │   Metabase, Keycloak, WSO2, Prometheus/Grafana, Headlamp
            │   │   Longhorn: volumes copied across the workers' 250 GiB disks
            │   └──────────────────────────────────────────┘
            │        ▲ manage        ▲ deploy        ▲ pull images   ▲ nightly dump
            ├── uat-rancher-01   uat-jenkins-01 ──push──► uat-harbor-01   uat-backup-01
            │   (Rancher GUI)    (builds images)        (registry,      (500 GiB of
            │                                            250 GiB)        backups)
```

- **Only two servers can be reached from the internet:** the VPN server
  (WireGuard, and SSH from your own IP) and the load balancer (ports 80 and
  443). Everything else, including Rancher, Jenkins, Harbor and SSH to the
  other servers, is used **through the VPN**.
- **Website visitors** → load balancer → NGINX Ingress Controller on a worker
  → Odoo (or Metabase, Grafana, Keycloak, ...).
- **Kubernetes** is [k3s](https://k3s.io) (the same as in the single-server
  setup) with 3 control-plane servers, so the cluster survives the loss of
  one of them. Apps run only on the 3 workers.
- **Storage** is [Longhorn](https://longhorn.io): every Kubernetes volume
  (database, Odoo filestore, ...) is kept on 2 workers, so a worker can fail
  without data loss and pods can move between workers.
- **Jenkins** builds the Odoo image with your modules, pushes it to
  **Harbor**, and installs/upgrades modules in the cluster: the repository's
  `Jenkinsfile`, unchanged except for the image name.
- **Backup** saves every Odoo database and filestore each night.

### What is automatic and what you do by hand

| Done by `terraform apply` (Steps 1–6) | Done by you, with a script each (Steps 7–16) |
|---|---|
| Private network, firewalls, SSH key, project | Connect to the VPN |
| All 12 droplets and 5 volumes | Install Longhorn and NGINX Ingress (2 scripts) |
| WireGuard VPN with your client file | Deploy the apps (`deploy-k8s.sh`) |
| HAProxy load balancer | DNS records and HTTPS (optional) |
| 3-node Kubernetes control plane + 3 workers joined | Jenkins credentials and job |
| Harbor registry, Jenkins + Docker, Rancher | Import the cluster into Rancher |
| Backup server with a nightly job | Give the backup server access to the cluster |

---

## 2. Words used in this guide

| Word | Meaning |
|------|---------|
| **Droplet** | A virtual server at DigitalOcean. |
| **Volume** (block storage) | An extra disk attached to a droplet. It survives if the droplet is deleted. |
| **VPC** | A private network between your droplets. Traffic inside it is not on the internet and is free. |
| **Cloud Firewall** | DigitalOcean's firewall in front of the droplets: only the traffic it allows gets through. |
| **Terraform** | A tool that reads the `.tf` files here and creates (or changes, or deletes) the matching resources in DigitalOcean. |
| **State** (`terraform.tfstate`) | Terraform's record of what it created. It contains passwords: keep it private and safe. |
| **SSH** | The secure way to log in to a Linux server's command line. |
| **VPN / WireGuard** | Puts your computer "inside" the private network, so you can open the private servers. |
| **Kubernetes / k3s** | Runs the apps in containers across several servers and restarts them when something fails. k3s is a small Kubernetes. |
| **Control plane / worker** | Control-plane servers run Kubernetes itself; workers run the apps. |
| **kubectl** | The command-line tool to talk to Kubernetes. |
| **Longhorn** | Storage for Kubernetes: makes volumes from the workers' disks and keeps copies on several workers. |
| **Ingress (NGINX Ingress Controller)** | The "front door" inside Kubernetes that sends `odoo.example.com` to Odoo, `grafana.example.com` to Grafana, ... |
| **HAProxy** | The load balancer program on `uat-lb-01`. |
| **Harbor** | A private registry for container images (your own Docker Hub). |
| **Rancher** | A web interface to see and manage Kubernetes clusters. |
| **Jenkins** | Runs the pipeline that builds and deploys your Odoo modules. |
| **sslip.io** | A free public DNS service: `odoo.203.0.113.7.sslip.io` points to `203.0.113.7`. Lets you use names before you have your own domain. |

---

## 3. Before you start: accounts and tools

### Accounts

1. A **DigitalOcean account** with a payment method:
   <https://cloud.digitalocean.com/registrations/new>.
2. **Check your droplet limit.** New accounts may create only a few droplets
   (often 3–10). This setup needs **12**, including 3 *General Purpose*
   droplets. In the control panel open **Settings → Team → Droplet limit**,
   or simply ask DigitalOcean support to raise the limit to 15 before you start.
3. A **GitHub account** with access to this repository (for Jenkins later).

### Tools on your computer

| Tool | Why | Install |
|------|-----|---------|
| **Terraform** 1.6 or newer | Creates the infrastructure | <https://developer.hashicorp.com/terraform/install> |
| **Git** | Downloads this repository | <https://git-scm.com/downloads> |
| **OpenSSH** client (`ssh`, `scp`, `ssh-keygen`) | Logs in to the servers | Built in on macOS, Linux and Windows 10/11 |
| **WireGuard** | The VPN app | <https://www.wireguard.com/install/> |
| **kubectl** (optional, recommended) | Talks to Kubernetes from your computer | <https://kubernetes.io/docs/tasks/tools/> |

Quick install commands:

- **macOS** (with [Homebrew](https://brew.sh)):

  ```bash
  brew install hashicorp/tap/terraform git kubectl
  ```

  and install WireGuard from the App Store.
- **Ubuntu / Debian**: follow the Terraform link above (HashiCorp's apt
  repository), then:

  ```bash
  sudo apt-get install -y git openssh-client wireguard
  ```

- **Windows**: install Terraform (download the zip, put `terraform.exe` in a
  folder on your `PATH`), Git for Windows and WireGuard for Windows. Run the
  commands of this guide in **Git Bash** (installed with Git), so they work
  as written.

Check:

```bash
terraform -version
```

```bash
ssh -V
```

---

## Step 1: Get the code

```bash
git clone https://github.com/kiran249/Terraform-odoo18.git
```

```bash
cd Terraform-odoo18/terraform
```

All Terraform commands below are run **in this `terraform` folder**.

---

## Step 2: Create an SSH key

An SSH key is a pair of files: a **private key** (stays on your computer,
never share it) and a **public key** (put on the servers). Skip this step if
you already have `~/.ssh/id_ed25519.pub`.

```bash
ssh-keygen -t ed25519 -C "odoo-uat-admin"
```

Press **Enter** to accept the file name. A passphrase is recommended (you
type it when you connect). Terraform uploads `~/.ssh/id_ed25519.pub` to
DigitalOcean and puts it on every server.

---

## Step 3: Create a DigitalOcean API token

Terraform needs a token to act on your account.

1. In the control panel: **API → Tokens → Generate New Token**.
2. Name `terraform-odoo-uat`, expiration as you like, scope **Full Access**
   (or Custom with read/write for droplet, volume, vpc, firewall, ssh_key,
   tag and project).
3. Copy the token now (it is shown once).

Give it to Terraform as an environment variable, in the same terminal you run
Terraform from (repeat in every new terminal):

```bash
export DIGITALOCEAN_TOKEN='dop_v1_paste_your_token_here'
```

Never put the token in a file that goes to Git.

---

## Step 4: Fill in your settings

```bash
cp terraform.tfvars.example terraform.tfvars
```

Find your computer's public IP address:

```bash
curl -4 ifconfig.me
```

Open `terraform.tfvars` in an editor and change at least:

```hcl
admin_ssh_cidrs = ["203.0.113.10/32"]   # your IP from above, followed by /32
region          = "blr1"                # the data centre closest to your users
```

Everything else already matches the sheet. All settings, with explanations,
are in [`variables.tf`](variables.tf). The most useful ones:

| Setting | Default | Meaning |
|---------|---------|---------|
| `admin_ssh_cidrs` | – (required) | Who may SSH to the VPN server (your IP). |
| `region` | `blr1` | DigitalOcean data centre. Check that General Purpose droplets are offered there (the control panel's Create Droplet page shows it). |
| `environment` | `uat` | Prefix of every name. |
| `ssh_public_key_path` | `~/.ssh/id_ed25519.pub` | Your public key from Step 2. |
| `vpn_clients` | `["admin"]` | One VPN file per person/device. |
| `control_plane_count` | `3` | The sheet marks CP03 as *optional*. Keep **3**: with 2, the cluster stops when **either** fails (etcd needs a majority), so 2 is less safe than 1. Use 1 to save $48 (no control-plane redundancy). |
| `worker_count`, `size_*`, `*_volume_size` | as in the sheet | Server sizes and disks. |
| `backup_databases` | `["ifmis-demo-test"]` | Databases saved every night. |
| `k3s_channel` | `v1.34` | Kubernetes version line. Must be supported by Rancher. |

> **Your home or office network** must not use the same addresses as the VPC
> (`10.20.0.0/16`) or the VPN (`10.99.0.0/24`). If it does, change `vpc_cidr`
> or `vpn_subnet`.

---

## Step 5: Create the servers (terraform apply)

**5.1 Download the providers** (plugins Terraform needs). Once:

```bash
terraform init
```

It should end with *Terraform has been successfully initialized!*

**5.2 See what will be created.** Nothing changes yet:

```bash
terraform plan
```

Read the summary at the end. It should say **`Plan: 29 to add, 0 to change,
0 to destroy`** (12 droplets, 5 volumes, VPC, 3 firewalls, 4 tags, SSH key,
project and 3 generated passwords).

**5.3 Create everything.** Billing starts now:

```bash
terraform apply
```

Type `yes` when asked. It takes about **3–5 minutes**. At the end Terraform
prints the **outputs**: every server's addresses, the load balancer's public
IP, and **`next_steps`** with the commands of the next steps already filled
in with your addresses. Show them again at any time:

```bash
terraform output
```

```bash
terraform output -raw next_steps
```

**If `apply` fails:**

- *"droplet limit exceeded"*: raise the droplet limit (Section 3), then run
  `terraform apply` again; it continues where it stopped.
- *"size not available in region"*: choose another `region` (or size).
- *"... ip_range overlaps"*: another VPC of yours uses `10.20.0.0/16`; change
  `vpc_cidr`.
- Anything else: read the error, fix the setting, run `terraform apply` again.

> **Keep `terraform.tfstate` safe.** It is Terraform's memory of what it
> created, and it holds the generated passwords. Without it, Terraform can no
> longer change or delete these servers. Back it up (not to Git: the
> `.gitignore` already excludes it).

---

## Step 6: Wait for every server to finish its setup

`terraform apply` only **creates** the droplets. Each one then installs its
software by itself on its first boot (the scripts in [`scripts/`](scripts)).
This takes about **10–20 minutes** (Rancher and Harbor are the slowest).

Check the progress with the command under **1)** of `terraform output -raw
next_steps` (copy that line and run it). It logs in to every server through
the VPN server (an *SSH jump*) and prints `DONE` or `still running` for each:

```bash
terraform output -raw next_steps
```

The first time, SSH asks *"Are you sure you want to continue connecting?"*:
type `yes`. Repeat every few minutes until every server says **DONE**.

**To watch one server's setup live** (replace the addresses with yours from
`terraform output servers`):

```bash
ssh -J root@<vpn-public-ip> root@<server-private-ip> tail -f /var/log/odoo-infra-setup.log
```

**If a server never says DONE**, its log ends with `SETUP FAILED at line ...`
and the error above it. Usually it is a temporary download problem: log in
and run the setup again (it is safe to repeat):

```bash
ssh -J root@<vpn-public-ip> root@<server-private-ip>
```

```bash
sudo bash /var/lib/cloud/instance/user-data.txt
```

---

## Step 7: Connect to the VPN

**7.1 Download your VPN file** (the second command in `next_steps`):

```bash
scp root@<vpn-public-ip>:/root/wireguard-clients/admin.conf ./uat-vpn.conf
```

**7.2 Import it:** open the WireGuard app → **Import tunnel(s) from file**
(Windows/macOS) → choose `uat-vpn.conf` → **Activate**. On Linux:

```bash
sudo cp uat-vpn.conf /etc/wireguard/uat.conf
```

```bash
sudo wg-quick up uat
```

On a phone: on the VPN server run `qrencode -t ansiutf8 < /root/wireguard-clients/admin.conf`
and scan the QR code with the WireGuard app.

**7.3 Check:** ping a private address, e.g. the first control-plane server:

```bash
ping <uat-k8s-cp01-private-ip>
```

Only traffic to the private network goes through the VPN; your normal
internet traffic does not. From now on, with the VPN on, you can SSH to any
server directly by its **private** IP (`ssh root@10.20.x.x`) and open the
private web pages.

**More people:** give each person their own file. On the VPN server:

```bash
sudo wg-add-client alice
```

then send them `/root/wireguard-clients/alice.conf` securely.

---

## Step 8: Check the Kubernetes cluster

**8.1 Save a kubeconfig** (the file that tells `kubectl` where the cluster is
and how to log in). Run the third command from `next_steps`; it looks like:

```bash
ssh root@<cp01-private-ip> "sed 's#server: https://127.0.0.1:6443#server: https://<lb-private-ip>:6443\n    tls-server-name: kubernetes#' /etc/rancher/k3s/k3s.yaml" > kubeconfig-uat.yaml
```

```bash
export KUBECONFIG=$PWD/kubeconfig-uat.yaml
```

This file gives **full control** of the cluster: keep it private. It talks to
the cluster through the load balancer, so it keeps working if one
control-plane server is down.

**8.2 List the nodes:**

```bash
kubectl get nodes -o wide
```

You should see 6 nodes, all **Ready**: `uat-k8s-cp01..03` (roles
`control-plane,etcd`) and `uat-k8s-wk01..03`.

(No kubectl on your computer? Run the same `kubectl` commands on
`uat-k8s-cp01` as root instead.)

---

## Step 9: Install storage (Longhorn) and the web entrance (NGINX Ingress)

These run on the first control-plane server, from a copy of this repository.

**9.1 Log in to `uat-k8s-cp01` and get the code:**

```bash
ssh root@<cp01-private-ip>
```

```bash
git clone https://github.com/kiran249/Terraform-odoo18.git && cd Terraform-odoo18
```

(If the repository is private, Git asks for your GitHub user name and a
[personal access token](https://github.com/settings/tokens) as password.)

**9.2 Longhorn** (storage; 3–5 minutes):

```bash
sudo ./scripts/install-longhorn.sh
```

It creates the StorageClass `longhorn`, which keeps **2 copies** of every
volume on different workers. Check that all pods are `Running`:

```bash
kubectl -n longhorn-system get pods
```

**9.3 NGINX Ingress Controller** (the front door for websites), with the
extra settings for this multi-server cluster:

```bash
sudo EXTRA_VALUES=k8s/ingress/nginx-ingress-values-do.yaml ./scripts/install-nginx-ingress.sh
```

It runs one controller on each worker; the load balancer sends ports 80/443
to them. Check that there is one pod per worker:

```bash
kubectl -n nginx-ingress get pods -o wide
```

**Quick test** from your computer (not over the VPN, any browser):
`http://<load-balancer-public-ip>` should answer with an NGINX **404 Not
Found** page. That is correct: no website is configured yet.

---

## Step 10: Deploy Odoo and the other apps

Still on `uat-k8s-cp01`, in the `Terraform-odoo18` folder. This is the
repository's normal `deploy-k8s.sh` ([main README, Step 2](../README.md#step-2-deploy-everything-to-kubernetes)),
with four extra settings for this setup:

| Setting | Value | Why |
|---------|-------|-----|
| `STORAGE_CLASS` | `longhorn` | Volumes come from Longhorn instead of folders on one server. |
| `ODOO_REPLICAS` | `2` | Two Odoo pods on different workers (see [Sizing](#sizing-for-50-concurrent-users)). |
| `PUBLIC_HOST` | load balancer **public** IP | The address visitors use. |
| `DOMAIN` | `<lb-public-ip>.sslip.io` for now | Gives every app a name without buying a domain: `odoo.<ip>.sslip.io`, `grafana.<ip>.sslip.io`, ... Switch to your own domain in Step 12. |

Choose two strong passwords (keep them in a password manager):

- `POSTGRES_PASSWORD`: the password of Odoo's database user.
- `ODOO_ADMIN_PASSWD`: Odoo's **master password** (to create, back up and
  delete databases).

Run it (replace the IP and both passwords):

```bash
sudo STORAGE_CLASS=longhorn ODOO_REPLICAS=2 PUBLIC_HOST=203.0.113.7 DOMAIN=203.0.113.7.sslip.io POSTGRES_PASSWORD='choose-a-strong-password' ODOO_ADMIN_PASSWD='choose-a-master-password' ./scripts/deploy-k8s.sh
```

The first run takes **10–20 minutes** (the database replica copies the
primary; Metabase, Keycloak and WSO2 prepare their databases). It is safe to
run again later: it keeps existing passwords and data.

Check:

```bash
kubectl -n odoo18 get pods -o wide
```

```bash
kubectl get pvc -A
```

All pods should be `Running` (and `READY` like `1/1`), spread over the
workers, and every volume `Bound`.

Not wanted? Skip apps with `DEPLOY_WSO2=0`, `DEPLOY_KEYCLOAK=0`,
`DEPLOY_METABASE=0`, ... (all settings: [main README](../README.md#deploy-k8ssh-settings-reference)).

---

## Step 11: Open Odoo

In any browser (no VPN needed):

```
http://odoo.<lb-public-ip>.sslip.io
```

Create the database `ifmis-demo-test` there (with the master password from
Step 10), or let the first Jenkins `INSTALL` run create it (Step 14).

The other apps, and their logins, are listed in the
[main README](../README.md#services-urls-and-logins); with this setup their
addresses are:

| App | Address |
|-----|---------|
| Odoo | `http://odoo.<lb-ip>.sslip.io` |
| Metabase | `http://metabase.<lb-ip>.sslip.io` |
| Grafana (monitoring) | `http://grafana.<lb-ip>.sslip.io` |
| Keycloak (single sign-on) | `http://auth.<lb-ip>.sslip.io/admin` |
| Headlamp (Kubernetes UI) | `http://headlamp.<lb-ip>.sslip.io` |
| WSO2 API Manager | `https://<lb-private-ip>:30943/publisher` (VPN; moves to `apim.<domain>` with HTTPS) |
| Any app by NodePort (VPN) | `http://<lb-private-ip>:30080` (Odoo), `:30300`, `:30030`, `:30180`, `:30446` |

Their passwords are read with the `kubectl ... get secret` commands in the
main README (run them on `uat-k8s-cp01`, or on your computer with the
kubeconfig).

> Until Step 12 these pages are **plain HTTP**: passwords travel
> unencrypted. Fine for a first test; add HTTPS before real use.

---

## Step 12: Your own domain and HTTPS

**12.1 DNS records.** At your DNS provider (DreamHost, Cloudflare,
DigitalOcean DNS, ...) create **A records** pointing to the **load balancer
public IP**:

| Name | Type | Value |
|------|------|-------|
| `odoo`, `metabase`, `grafana`, `auth`, `headlamp`, `apim`, `gateway` | A | `<lb-public-ip>` |

(Or a single wildcard record `*` → `<lb-public-ip>`.) For names with an
environment suffix, such as `odoo-uat.example.com`, also pass
`HOST_SUFFIX=-uat` below. Check that a name resolves:

```bash
dig +short odoo.example.com
```

**12.2 A certificate** that covers all those names: a wildcard certificate
for `*.example.com` is simplest (from your certificate vendor, or free from
Let's Encrypt with a DNS challenge, e.g. `certbot certonly --manual
--preferred-challenges dns -d '*.example.com'`). Copy the certificate and key
files to `uat-k8s-cp01`.

**12.3 Switch the apps** (on `uat-k8s-cp01`, in `Terraform-odoo18`):

```bash
sudo STORAGE_CLASS=longhorn ODOO_REPLICAS=2 PUBLIC_HOST=<lb-public-ip> DOMAIN=example.com TLS_CERT=/root/cert.pem TLS_KEY=/root/key.pem ./scripts/deploy-k8s.sh
```

The certificate is installed in the NGINX Ingress Controller (HTTPS passes
through the load balancer untouched), HTTP is redirected to HTTPS, and Odoo,
Keycloak, Grafana and WSO2 move to the new names. Details, renewal and the
other options: [main README, HTTPS](../README.md#optional-https-with-your-own-certificate).

---

## Step 13: Harbor (image registry)

Harbor was installed automatically. With the VPN on, open:

```
http://<harbor-private-ip>
```

Log in as **admin** with the generated password (on your computer, in the
`terraform` folder):

```bash
terraform output -raw harbor_admin_password
```

Images go to the project **library** (already there, public inside the
private network, so the cluster pulls without a password). The Odoo image
will be:

```
<harbor-private-ip>/library/odoo18-custom-addons
```

Recommended: in Harbor, **Administration → Robot Accounts → New Robot
Account** with push/pull permission on `library`, and give Jenkins that robot
account instead of `admin`. Harbor serves plain HTTP **only inside the
private network**; Jenkins' Docker and every Kubernetes node were configured
for that automatically.

---

## Step 14: Jenkins (build and deploy your modules)

The pipeline is the repository's `Jenkinsfile`, explained in the
[main README, Steps 3–4](../README.md#step-3-set-up-jenkins). Differences in
this setup: Jenkins is on its own server, images go to Harbor, and the
cluster is reached with the kubeconfig from Step 8.

**14.1 Open Jenkins** (VPN on): `http://<jenkins-private-ip>:8080`. The unlock
password:

```bash
ssh root@<jenkins-private-ip> cat /var/lib/jenkins/secrets/initialAdminPassword
```

Install the suggested plugins (plus **Pipeline**, **Git**, **Credentials
Binding**, **Timestamper** if not included) and create your admin user.

**14.2 Credentials** (**Manage Jenkins → Credentials → System → Global → Add
Credentials**):

| ID (type exactly) | Kind | Value |
|-------------------|------|-------|
| `github-credentials` | Username with password | GitHub user + [personal access token](https://github.com/settings/tokens) |
| `dockerhub-credentials-new` | Username with password | **Harbor** user (`admin` or the robot account, e.g. `robot$jenkins`) and its password |
| `kubeconfig-odoo` | Secret file | Upload `kubeconfig-uat.yaml` from Step 8 |

(The second ID keeps its old name so the `Jenkinsfile` needs no other
change; it now holds the Harbor login.)

**14.3 Point the pipeline at Harbor.** In the repository's `Jenkinsfile`,
`environment` block, change the image name and push the change to GitHub:

```groovy
DOCKER_IMAGE = '<harbor-private-ip>/library/odoo18-custom-addons'
```

`ci/push-image.sh` and `ci/restore.sh` see the registry address in the name
and log in to Harbor instead of Docker Hub. Also check `GITHUB_REPO` and
`GITHUB_BRANCH` there: they must point to the repository and branch that hold
your `custom-addons/`.

**14.4 Create the job:** **New Item → Pipeline** → *Pipeline script from SCM*
→ Git → your repository URL, credentials `github-credentials`, branch, script
path `Jenkinsfile`. Click **Build Now** once (the first run fails at *Validate
Modules*: expected, it only loads the parameters).

**14.5 Run it:** **Build with Parameters** → `ACTION` = `INSTALL`, `MODULES`
= e.g. `dummy_test_module`. The run builds the image, pushes it to Harbor
(see it in Harbor under *library*), backs up the database, installs the
modules with a Kubernetes Job and rolls out the new image to both Odoo pods.
`UPGRADE` and `RESTORE` work as described in the main README.

---

## Step 15: Rancher (web GUI for the cluster)

Rancher was installed automatically on `uat-rancher-01`, on its own small
Kubernetes. With the VPN on, open:

```
https://<rancher-private-ip>:30443
```

The browser warns about the certificate (Rancher's own, self-signed): accept
it. The first-login (bootstrap) password:

```bash
ssh root@<rancher-private-ip> "kubectl -n cattle-system get secret bootstrap-secret -o go-template='{{.data.bootstrapPassword|base64decode}}{{\"\n\"}}'"
```

Log in as **admin**, set a new password, keep the **Server URL**
`https://<rancher-private-ip>:30443`.

**Import the UAT cluster:**

1. **☰ → Cluster Management → Import Existing → Generic**.
2. Cluster name `uat`, **Create**.
3. Copy the command for a self-signed certificate, the one that starts with
   `curl --insecure -sfL https://...`.
4. Run it on `uat-k8s-cp01` (SSH as root), or on your computer with the
   kubeconfig.
5. After 1–3 minutes the cluster shows **Active**. You can now see nodes,
   pods, logs and Longhorn volumes in Rancher.

---

## Step 16: Backups

What is backed up, and where:

| What | How | Where |
|------|-----|-------|
| Odoo databases + filestores | Nightly `odoo-backup` on `uat-backup-01` (repository scripts `ci/backup-db.sh`, `ci/backup-filestore.sh`) | `uat-backup-01:/backup/odoo/<date>/backups/` (500 GiB volume), kept `backup_retention_days` (14) days |
| Before every pipeline run | The Jenkins pipeline's Backup stage | Archived with each Jenkins build |
| Kubernetes itself (etcd) | k3s snapshots every 6 hours | Each control-plane server: `/var/lib/rancher/k3s/server/db/snapshots` |
| Volumes | Longhorn keeps 2 copies on different workers | Workers (protects against a failed worker, **not** against deletion) |

**16.1 Give the backup server access to the cluster** (once):

```bash
scp kubeconfig-uat.yaml root@<backup-private-ip>:/root/.kube/config
```

**16.2 Test it now:**

```bash
ssh root@<backup-private-ip> odoo-backup
```

It prints the dump and filestore files it created. Afterwards it runs
every night at `backup_hour_utc` (20:00 UTC by default); log:
`/var/log/odoo-backup.log`. Change the list of databases in
`/usr/local/sbin/odoo-backup` on the server (the `for db in ...` line).

**16.3 Restore** one night's backup with the repository's restore script
(main README, [Roll back](../README.md#roll-back-a-build-restore)): copy one
database's `*-db.dump` and `*-filestore.tar.gz` into a folder on a machine
with kubectl and Docker (for example the Jenkins server), and run
`ci/restore.sh` with `RESTORE_DIR` set to that folder.

**Recommended:** also copy `/backup` off-site, e.g. to a DigitalOcean Spaces
bucket with `rclone` or `s3cmd`. A backup in the same data centre does not
protect against losing the data centre.

---

## Sizing for 50 concurrent users

- **Workers (3 × 8 vCPU / 32 GiB)** have plenty of room: Odoo, PostgreSQL
  and its replica, Metabase, Keycloak, WSO2 and monitoring together need about
  10–14 GiB of RAM. One worker can fail and the other two still carry
  everything.
- **Odoo** runs in its default (threaded) mode, where one pod uses about one
  CPU core. `ODOO_REPLICAS=2` gives two pods on different workers that share
  the filestore (and the login sessions in it) through a Longhorn
  *ReadWriteMany* volume. That is comfortable for 50 concurrent users; use 3
  for heavy use (reports, imports):

  ```bash
  kubectl -n odoo18 scale deploy/odoo --replicas=3
  ```

  (Pass the same `ODOO_REPLICAS` to later `deploy-k8s.sh` runs, which would
  otherwise reset it.)
- **Volume sizes.** The repository's claims are small (database 10 GiB,
  filestore 10 GiB). Longhorn can grow them while running, e.g. the database
  to 50 GiB:

  ```bash
  kubectl -n odoo18 patch pvc postgres-pvc -p '{"spec":{"resources":{"requests":{"storage":"50Gi"}}}}'
  ```

  With 2 copies of each volume, the 3 × 250 GiB of worker disks hold about
  250 GiB of volumes (Longhorn keeps 30% of each disk free by default).
- **Monitoring.** Grafana (Step 11) shows CPU, memory and PostgreSQL load;
  DigitalOcean's **Graphs** tab per droplet shows the servers themselves
  (the monitoring agent is enabled on every droplet).

---

## Changing things later

**Change a setting** in `terraform.tfvars`, then:

```bash
terraform plan
```

```bash
terraform apply
```

**Always read the plan first.** Lines with `-/+` or *"must be replaced"*
mean a server will be **deleted and created again (its disk is wiped)**.

| Change | What happens |
|--------|--------------|
| A droplet size (`size_*`) | The droplet is resized: it is switched off for a few minutes and keeps its disk. |
| A volume size (`*_volume_size`) | The volume grows (never shrinks). Then grow the filesystem on the server: `resize2fs /dev/disk/by-id/scsi-0DO_Volume_<volume-name>`. |
| `admin_ssh_cidrs` (your IP changed) | Firewall updated in seconds. |
| The setup scripts in `scripts/` | Nothing: they only run on a droplet's first boot (`ignore_changes`), so editing them never wipes a server. New droplets use the new version. |
| `worker_count` 3 → 4 | A new worker is created and joins the cluster by itself. Then add it to the load balancer by hand: on `uat-lb-01`, add `server node04 <new-ip>:<port> check inter 5s fall 3 rise 2` to every backend of `/etc/haproxy/haproxy.cfg`, run `haproxy -c -f /etc/haproxy/haproxy.cfg && systemctl reload haproxy`. |
| `control_plane_count`, `vpc_cidr`, `region`, `environment` | Rebuilds servers: **not** for a running environment. |

**Updates of the operating system:** Ubuntu installs security updates by
itself (unattended-upgrades). Reboot servers now and then, one at a time
(workers: first `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`,
afterwards `kubectl uncordon <node>`).

**Store the state remotely** (recommended for a team): Terraform can keep
`terraform.tfstate` in a DigitalOcean Spaces bucket instead of on your
computer (an `s3` backend). See
<https://docs.digitalocean.com/products/spaces/reference/terraform-backend/>.

---

## Security notes

- **Only 3 ports are open to the internet:** UDP 51820 (VPN), TCP 80/443 on
  the load balancer, and SSH on the VPN server **from `admin_ssh_cidrs`
  only**. Everything else is reachable only from inside the VPC or over the
  VPN. Check in the control panel: **Networking → Firewalls**.
- **Secrets:** the DigitalOcean token (environment variable only),
  `terraform.tfstate` (holds the generated passwords), the VPN files and
  `kubeconfig-uat.yaml` each give access. Never commit them; the
  `.gitignore` excludes them.
- **Remove access** of a VPN user: on the VPN server delete their `[Peer]`
  block from `/etc/wireguard/wg0.conf`, then `systemctl restart wg-quick@wg0`.
- **Harbor and Jenkins** use plain HTTP inside the private network, which
  only VPN users and the servers can reach.
- **Change default passwords** shown in the main README after the first
  login (Grafana, Keycloak, WSO2, Rancher, Harbor).
- The load balancer forwards TCP, so apps see the load balancer's address
  instead of the visitor's.

---

## Troubleshooting

| Problem | Check / fix |
|---------|-------------|
| `terraform` says *"Unable to authenticate"* / 401 | `DIGITALOCEAN_TOKEN` not set in this terminal, or wrong/expired. Step 3. |
| SSH to the VPN server times out | Your public IP changed: update `admin_ssh_cidrs`, `terraform apply`. |
| SSH asks for a password | Wrong key: `ssh -i ~/.ssh/id_ed25519 ...`, or the key in `ssh_public_key_path` is not the one you use. |
| Private IPs do not answer | VPN not active (WireGuard app), or your local network uses `10.20.x.x` / `10.99.x.x` (Step 4 note). |
| A server's setup failed | `tail -n 50 /var/log/odoo-infra-setup.log` on it; re-run `sudo bash /var/lib/cloud/instance/user-data.txt`. |
| `kubectl get nodes` shows fewer than 6 nodes | The missing server is still setting up (Step 6), or check its log. On a worker: `journalctl -u k3s-agent -f`; on a control plane: `journalctl -u k3s -f`. |
| A pod stays `Pending` | `kubectl -n odoo18 describe pod <pod>` → *Events* at the bottom. Volumes not ready: `kubectl -n longhorn-system get pods`. |
| `ImagePullBackOff` for the Harbor image | The image name in the Jenkinsfile must start with Harbor's private IP; the project must be `library` (or another **public** project). On a worker: `crictl pull <image>`. |
| Website does not open | `http://<lb-public-ip>` should give NGINX 404 (Step 9). If not: HAProxy status page `http://<lb-private-ip>:8404/stats` (VPN) shows which workers are down; `kubectl -n nginx-ingress get pods -o wide`. |
| `odoo.<domain>` gives 404 | `deploy-k8s.sh` was not run with that `DOMAIN` (Step 10/12); `kubectl get ingress -A`. |
| Rancher shows the cluster as *Unavailable* | On the cluster: `kubectl -n cattle-system logs deploy/cattle-cluster-agent`. The cluster must reach `https://<rancher-private-ip>:30443`. |
| Jenkins *Docker push* fails with *"http: server gave HTTP response to HTTPS client"* | `/etc/docker/daemon.json` on Jenkins must list Harbor's IP under `insecure-registries`; `systemctl restart docker`. |
| `odoo-backup` says no kubeconfig | Step 16.1. |

Useful commands on a cluster node or with the kubeconfig:

```bash
kubectl get nodes -o wide                      # servers in the cluster
kubectl get pods -A -o wide                    # everything running, and where
kubectl -n odoo18 logs -f deploy/odoo          # Odoo log
kubectl -n longhorn-system get volumes.longhorn.io   # Longhorn volumes and their health
```

---

## Destroying everything

This **deletes all 12 servers and all 5 volumes, with all data and
backups**. Download what you need first (database backups from
`uat-backup-01`, Harbor images, Jenkins jobs).

```bash
terraform destroy
```

Type `yes`. Billing stops when it finishes. Longhorn's volumes live on the
worker volumes, so they are gone too. Check the control panel afterwards
for leftovers (snapshots you made by hand are not deleted).

---

## Files in this folder

| File | Contents |
|------|----------|
| `versions.tf` | Terraform and provider versions; the DigitalOcean provider (token from `DIGITALOCEAN_TOKEN`). |
| `variables.tf` | Every setting, its default (= the sheet) and explanation. |
| `terraform.tfvars.example` | Template for your `terraform.tfvars`. |
| `main.tf` | Names, tags, SSH key, VPC, generated passwords, project. |
| `firewall.tf` | Cloud Firewalls (what may reach what). |
| `edge.tf` | `uat-vpn-01` and `uat-lb-01`. |
| `kubernetes.tf` | Control-plane servers, workers and the workers' volumes. |
| `services.tf` | Rancher, Jenkins, Harbor (+ volume), Backup (+ volume). |
| `outputs.tf` | What `terraform output` shows (addresses, cost estimate, next steps). |
| `scripts/common.sh` | Shared first-boot helpers (logging, apt, volume mounting, Docker, kubectl). |
| `scripts/vpn.sh` | WireGuard server, client files, `wg-add-client`. |
| `scripts/lb.sh` | HAProxy configuration. |
| `scripts/k3s-node.sh` | k3s control-plane servers and workers (Longhorn prerequisites, Harbor access). |
| `scripts/rancher.sh` | k3s + NGINX Ingress + Rancher (repository scripts). |
| `scripts/jenkins.sh` | Docker + Jenkins (repository's `setup-ubuntu-server.sh`) + kubectl. |
| `scripts/harbor.sh` | Harbor with Trivy, data on the volume. |
| `scripts/backup.sh` | Nightly backup job (repository's `ci/backup-*.sh`). |

Repository files added or extended for this setup: `scripts/install-longhorn.sh`,
`k8s/ingress/nginx-ingress-values-do.yaml`, the `STORAGE_CLASS` and
`ODOO_REPLICAS` settings of `scripts/deploy-k8s.sh`, `EXTRA_VALUES` of
`scripts/install-nginx-ingress.sh`, and registry detection in
`ci/push-image.sh` / `ci/restore.sh`. All are optional: the single-server
setup of the main README works as before.
