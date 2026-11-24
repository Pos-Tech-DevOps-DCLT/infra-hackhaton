variable "name_prefix" { type = string }
variable "oidc_provider_arn" { type = string }
variable "oidc_provider_url" { type = string }
variable "sqs_queue_arn" { type = string }
variable "dynamodb_table_arn" { type = string }
variable "secrets_arn_pattern" {
  description = "ARN (com wildcard) dos secrets que o External Secrets pode ler"
  type        = string
}
