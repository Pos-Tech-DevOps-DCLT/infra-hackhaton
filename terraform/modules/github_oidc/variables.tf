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
variable "infra_repository" {
  description = "Repo de infra (GitOps) que roda o workflow de rightsizing"
  type        = string
  default     = "infra-hackhaton"
}
variable "cluster_name" {
  description = "Cluster EKS (primário) cujo Prometheus o rightsizing consulta"
  type        = string
}
variable "rightsizing_k8s_group" {
  description = "Grupo Kubernetes da role de rightsizing (casa com o RBAC em charts/observability-extras)"
  type        = string
  default     = "rightsizing-readers"
}
