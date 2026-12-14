terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "k8s-gitops-platform"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

locals {
  name = "k8s-${var.environment}"
}

module "network" {
  source      = "../../modules/network"
  name        = local.name
  vpc_cidr    = var.vpc_cidr
  admin_cidrs = var.admin_cidrs
}

module "compute" {
  source               = "../../modules/compute"
  name                 = local.name
  subnet_ids           = module.network.public_subnet_ids
  security_group_id    = module.network.node_sg_id
  ssh_public_key_path  = var.ssh_public_key_path
  master_instance_type = var.master_instance_type
  worker_instance_type = var.worker_instance_type
  worker_count         = var.worker_count
}

# Hand-off to Ansible: render the inventory from real IPs, so there is no copy-paste.
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../../../ansible/inventory/hosts.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/inventory.tftpl", {
    master_public_ip   = module.compute.master_public_ip
    master_private_ip  = module.compute.master_private_ip
    worker_public_ips  = module.compute.worker_public_ips
    worker_private_ips = module.compute.worker_private_ips
    ssh_key            = var.ssh_private_key_path
  })
}
