variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "admin_cidrs" {
  description = "Your public IP as /32, e.g. [\"203.0.113.10/32\"]"
  type        = list(string)
  validation {
    condition     = !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Do not open SSH/API to the whole internet. Use your IP /32."
  }
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/k8s-gitops.pub"
}

variable "ssh_private_key_path" {
  type    = string
  default = "~/.ssh/k8s-gitops"
}

variable "master_instance_type" {
  type    = string
  default = "t3.medium"
}

variable "worker_instance_type" {
  type    = string
  default = "t3.medium"
}

variable "worker_count" {
  type    = number
  default = 2
}
