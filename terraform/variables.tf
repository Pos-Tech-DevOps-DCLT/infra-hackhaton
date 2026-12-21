# ── Geral ────────────────────────────────────────────────────────────────────
variable "aws_region" {
  description = "Região PRIMÁRIA"
  type        = string
  default     = "us-east-2"
}

variable "dr_region" {
  description = "Região de DR (warm standby)"
  type        = string
  default     = "us-west-2"
}

variable "project_name" {
  type    = string
  default = "solidarytech"
}

variable "environment" {
  description = "Sufixo curto usado em nomes de recursos (a tag Environment é sempre 'Production')"
  type        = string
  default     = "prod"
}

variable "owner" {
  description = "Time responsável (tag Owner)"
  type        = string
  default     = "DCLT-Platform"
}

variable "extra_tags" {
  type    = map(string)
  default = {}
}

# ── DR ───────────────────────────────────────────────────────────────────────
variable "enable_dr" {
  description = "true = mantém o ambiente espelho (warm standby) na região de DR. `terraform apply -var enable_dr=true` sobe tudo com 1 comando."
  type        = bool
  default     = true
}

# ── Rede ─────────────────────────────────────────────────────────────────────
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "dr_vpc_cidr" {
  description = "CIDR da VPC de DR (diferente da primária, permite peering futuro)"
  type        = string
  default     = "10.1.0.0/16"
}

variable "az_count" {
  type    = number
  default = 2
}

variable "single_nat_gateway" {
  description = "1 NAT compartilhado (barato) vs 1 por AZ (HA). Ver docs/FINOPS.md"
  type        = bool
  default     = true
}

# ── EKS ──────────────────────────────────────────────────────────────────────
variable "eks_cluster_version" {
  type    = string
  default = "1.35"
}

variable "eks_node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}

variable "eks_node_desired_size" {
  type    = number
  default = 2
}

variable "eks_node_min_size" {
  type    = number
  default = 2
}

variable "eks_node_max_size" {
  type    = number
  default = 5
}

variable "dr_eks_node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}

variable "dr_eks_node_desired_size" {
  description = "Warm standby: capacidade mínima. O dr-failover.sh escala para dr_eks_node_failover_size."
  type        = number
  default     = 1
}

variable "dr_eks_node_min_size" {
  type    = number
  default = 1
}

variable "dr_eks_node_max_size" {
  type    = number
  default = 5
}

variable "eks_public_access_cidrs" {
  description = "Restrinja ao seu IP/VPN (ex: [\"200.0.0.1/32\"]) em produção"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "eks_admin_principal_arns" {
  description = "ARNs IAM com cluster-admin (além do criador). Ex: colegas do grupo."
  type        = list(string)
  default     = []
}

# ── ECR ──────────────────────────────────────────────────────────────────────
variable "ecr_repositories" {
  type    = list(string)
  default = ["ngo-service", "donation-service", "volunteer-service"]
}

# ── RDS ──────────────────────────────────────────────────────────────────────
variable "rds_engine_version" {
  type    = string
  default = "16"
}

variable "rds_instance_class" {
  type    = string
  default = "db.t3.small"
}

variable "rds_multi_az" {
  description = "Multi-AZ no primário: dobra o custo do RDS. Recomendado em produção real."
  type        = bool
  default     = false
}

# ── DynamoDB ─────────────────────────────────────────────────────────────────
variable "dynamodb_table_name" {
  type    = string
  default = "SolidaryTechVolunteers"
}

# ── FinOps ───────────────────────────────────────────────────────────────────
variable "budget_monthly_limit_usd" {
  type    = number
  default = 600
}

variable "budget_alert_emails" {
  description = "E-mails que recebem alertas de orçamento e anomalias de custo"
  type        = list(string)
}

variable "budget_filter_by_project_tag" {
  description = "Só ative após ativar a tag Project como cost allocation tag (leva até 24h)"
  type        = bool
  default     = false
}

# ── CI/CD ────────────────────────────────────────────────────────────────────
variable "github_org" {
  type    = string
  default = "Pos-Tech-DevOps-DCLT"
}

variable "github_ci_repositories" {
  type = list(string)
  default = [
    "ngo-service-hackhaton",
    "donation-service-hackhaton",
    "volunteer-service-hackhaton",
  ]
}

variable "create_github_oidc_provider" {
  description = "false se a conta já possui o provider do GitHub Actions"
  type        = bool
  default     = true
}

# ── DNS failover (opcional) ──────────────────────────────────────────────────
variable "dns_failover" {
  description = "Preencha após instalar o ingress-nginx nos dois clusters. null = desabilitado."
  type = object({
    zone_id          = string
    record_name      = string
    primary_endpoint = string
    dr_endpoint      = string
  })
  default = null
}

variable "rds_backup_retention_days" {
  description = "Dias de backup do RDS. Free plan da AWS limita (use 1); em produção real: 7+"
  type        = number
  default     = 7
}
