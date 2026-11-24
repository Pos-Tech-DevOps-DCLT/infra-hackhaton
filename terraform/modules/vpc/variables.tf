variable "name_prefix" { type = string }
variable "vpc_cidr" { type = string }
variable "az_count" {
  type    = number
  default = 2
}
variable "single_nat_gateway" {
  description = "true = 1 NAT Gateway compartilhado (FinOps). false = 1 NAT por AZ (HA de egress)."
  type        = bool
  default     = true
}
variable "cluster_name" {
  description = "Nome do cluster EKS (tags kubernetes.io/cluster/*)"
  type        = string
}
