variable "name" {
  type = string
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "admin_cidrs" {
  description = "CIDRs allowed to SSH and reach the Kubernetes API (your IP /32)"
  type        = list(string)
}
