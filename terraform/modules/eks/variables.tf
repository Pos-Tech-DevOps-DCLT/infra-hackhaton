variable "name_prefix" { type = string }
variable "cluster_version" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "node_instance_types" { type = list(string) }
variable "node_desired_size" { type = number }
variable "node_min_size" { type = number }
variable "node_max_size" { type = number }
variable "node_disk_size" {
  type    = number
  default = 30
}
variable "node_capacity_type" {
  description = "ON_DEMAND ou SPOT"
  type        = string
  default     = "ON_DEMAND"
}
variable "public_access_cidrs" {
  description = "CIDRs com acesso ao endpoint público da API do EKS"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "admin_principal_arns" {
  description = "IAM principals (users/roles) com cluster-admin via EKS Access Entries"
  type        = list(string)
  default     = []
}
variable "log_retention_days" {
  type    = number
  default = 7
}
variable "resource_tags" {
  description = "Tags FinOps aplicadas explicitamente em EC2/EBS dos nós (default_tags não propaga para o ASG)"
  type        = map(string)
}
