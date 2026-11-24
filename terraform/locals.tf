locals {
  name_prefix    = "${var.project_name}-${var.environment}"
  dr_name_prefix = "${var.project_name}-${var.environment}-dr"

  # ── Política de tags FinOps ────────────────────────────────────────────────
  # Aplicada via default_tags nos DOIS providers (primário e DR), portanto todo
  # recurso taggeável herda as tags. Recursos que o default_tags não alcança
  # (EC2/EBS criados pelo ASG) recebem as tags pelo launch template do EKS.
  common_tags = merge(var.extra_tags, {
    Project     = "SolidaryTech"
    Environment = "Production"
    CostCenter  = "NGO-Core"
    ManagedBy   = "Terraform"
    Repository  = "infra-hackhaton"
    Owner       = var.owner
  })

  primary_tags = merge(local.common_tags, { DRRole = "primary" })
  dr_tags      = merge(local.common_tags, { DRRole = "standby" })

  account_id = data.aws_caller_identity.current.account_id

  # ARNs derivados por nome (evita dependência circular com o DynamoDB global)
  dynamodb_arn_primary = "arn:aws:dynamodb:${var.aws_region}:${local.account_id}:table/${var.dynamodb_table_name}"
  dynamodb_arn_dr      = "arn:aws:dynamodb:${var.dr_region}:${local.account_id}:table/${var.dynamodb_table_name}"
  secrets_arn_primary  = "arn:aws:secretsmanager:${var.aws_region}:${local.account_id}:secret:${var.project_name}/*"
  secrets_arn_dr       = "arn:aws:secretsmanager:${var.dr_region}:${local.account_id}:secret:${var.project_name}/*"
}

data "aws_caller_identity" "current" {}

# Garante que as tags obrigatórias nunca sejam removidas/sobrescritas.
check "mandatory_tags" {
  assert {
    condition     = alltrue([for k in ["Project", "Environment", "CostCenter"] : contains(keys(local.common_tags), k)])
    error_message = "Tags obrigatórias FinOps ausentes: Project, Environment, CostCenter."
  }
}
