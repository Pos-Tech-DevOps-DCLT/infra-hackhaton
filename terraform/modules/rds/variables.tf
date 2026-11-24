variable "name_prefix" { type = string }
variable "project_name" { type = string }
variable "vpc_id" { type = string }
variable "subnet_ids" { type = list(string) }
variable "allowed_security_group_ids" { type = list(string) }
variable "engine_version" {
  type    = string
  default = "16"
}
variable "instance_class" {
  type    = string
  default = "db.t3.small"
}
variable "allocated_storage" {
  type    = number
  default = 20
}
variable "max_allocated_storage" {
  description = "Storage autoscaling (0 desliga)"
  type        = number
  default     = 100
}
variable "multi_az" {
  type    = bool
  default = false
}
variable "backup_retention_period" {
  description = "Precisa ser >= 1 para permitir read replica cross-region"
  type        = number
  default     = 7
}
variable "master_username" {
  type    = string
  default = "dbadmin"
}
variable "donation_db_name" {
  type    = string
  default = "donation_db"
}
variable "ngo_db_name" {
  description = "Criado depois do apply por scripts/init-databases.sh (mesma instância RDS)"
  type        = string
  default     = "ngo_db"
}
variable "dr_region" {
  description = "Réplica do secret nesta região (vazio = sem réplica)"
  type        = string
  default     = ""
}
variable "dr_host" {
  description = "Endpoint da read replica (inclui no secret para o failover)"
  type        = string
  default     = ""
}
