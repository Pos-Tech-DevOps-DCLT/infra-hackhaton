variable "name_prefix" { type = string }
variable "vpc_cidr" { type = string }
variable "az_count" {
  type    = number
  default = 2
}
variable "single_nat_gateway" {
  type    = bool
  default = true
}
variable "eks_cluster_version" { type = string }
variable "eks_node_instance_types" { type = list(string) }
variable "eks_node_desired_size" { type = number }
variable "eks_node_min_size" { type = number }
variable "eks_node_max_size" { type = number }
variable "eks_node_disk_size" {
  type    = number
  default = 30
}
variable "eks_node_capacity_type" {
  type    = string
  default = "ON_DEMAND"
}
variable "eks_public_access_cidrs" {
  type    = list(string)
  default = ["0.0.0.0/0"]
}
variable "eks_admin_principal_arns" {
  type    = list(string)
  default = []
}
variable "dynamodb_table_arn" {
  description = "ARN da tabela DynamoDB NESTA região (primária ou réplica)"
  type        = string
}
variable "secrets_arn_pattern" { type = string }
variable "sqs_alarm_actions" {
  type    = list(string)
  default = []
}
variable "resource_tags" {
  description = "Tags FinOps obrigatórias (repassadas ao launch template dos nós)"
  type        = map(string)
}
