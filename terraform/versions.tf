# Which Terraform and which providers (plugins) this code needs.
# "terraform init" downloads them.
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    # Creates the droplets, volumes, VPC, firewalls, ... in DigitalOcean.
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.70"
    }
    # Generates the random passwords / tokens below.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# The DigitalOcean API token is read from the environment variable
# DIGITALOCEAN_TOKEN (see README, step 3). Never write it into a .tf file.
provider "digitalocean" {}
