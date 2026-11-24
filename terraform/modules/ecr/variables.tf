variable "name_prefix" { type = string }
variable "repository_names" { type = list(string) }
variable "image_retention_count" {
  type    = number
  default = 15
}
variable "replicate_to_region" {
  description = "Região de DR para replicação de imagens. Vazio = sem replicação."
  type        = string
  default     = ""
}
