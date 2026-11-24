variable "table_name" {
  description = "Precisa bater com AWS_DYNAMODB_TABLE do volunteer-service"
  type        = string
  default     = "SolidaryTechVolunteers"
}
variable "hash_key" {
  type    = string
  default = "volunteer_id"
}
variable "replica_regions" {
  description = "Regiões das réplicas da Global Table (DR). Vazio = tabela regional."
  type        = list(string)
  default     = []
}
