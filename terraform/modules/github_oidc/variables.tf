variable "name_prefix" { type = string }
variable "github_org" { type = string }
variable "repositories" {
  description = "Repos (nome) autorizados a assumir a role. Ex: [\"donation-service-hackhaton\"]"
  type        = list(string)
}
variable "ecr_repository_arns" { type = list(string) }
variable "create_oidc_provider" {
  description = "false se o provider token.actions.githubusercontent.com já existir na conta"
  type        = bool
  default     = true
}
