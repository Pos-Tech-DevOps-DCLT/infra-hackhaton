# ═══════════════════════════════════════════════════════════════════════════
#  DR Ativo-Passivo (Warm Standby): us-east-2 (ativo)  →  us-west-2 (standby)
#  Dados replicados continuamente: RDS (read replica), DynamoDB (global table),
#  Secrets Manager (replica) e ECR (replicação de imagens).
#  Estado do cluster: GitOps (ArgoCD relê o Git no cluster DR).
# ═══════════════════════════════════════════════════════════════════════════

# ── Dados globais / multi-região ─────────────────────────────────────────────
module "dynamodb" {
  source = "./modules/dynamodb"

  table_name      = var.dynamodb_table_name
  replica_regions = var.enable_dr ? [var.dr_region] : []
}

module "ecr" {
  source = "./modules/ecr"

  name_prefix         = local.name_prefix
  repository_names    = var.ecr_repositories
  replicate_to_region = var.enable_dr ? var.dr_region : ""
}

# ── Região PRIMÁRIA ──────────────────────────────────────────────────────────
module "primary" {
  source = "./modules/regional_stack"

  name_prefix              = local.name_prefix
  vpc_cidr                 = var.vpc_cidr
  az_count                 = var.az_count
  single_nat_gateway       = var.single_nat_gateway
  eks_cluster_version      = var.eks_cluster_version
  eks_node_instance_types  = var.eks_node_instance_types
  eks_node_desired_size    = var.eks_node_desired_size
  eks_node_min_size        = var.eks_node_min_size
  eks_node_max_size        = var.eks_node_max_size
  eks_public_access_cidrs  = var.eks_public_access_cidrs
  eks_admin_principal_arns = var.eks_admin_principal_arns
  dynamodb_table_arn       = local.dynamodb_arn_primary
  secrets_arn_pattern      = local.secrets_arn_primary
  resource_tags            = local.primary_tags
}

module "rds" {
  source = "./modules/rds"

  name_prefix                = local.name_prefix
  project_name               = var.project_name
  vpc_id                     = module.primary.vpc_id
  subnet_ids                 = module.primary.private_subnet_ids
  allowed_security_group_ids = [module.primary.cluster_security_group_id]
  engine_version             = var.rds_engine_version
  instance_class             = var.rds_instance_class
  multi_az                   = var.rds_multi_az
  backup_retention_period    = var.rds_backup_retention_days
  dr_region                  = var.enable_dr ? var.dr_region : ""
  dr_host                    = var.enable_dr ? module.rds_replica[0].address : ""
}

# ── Região de DR (standby) ───────────────────────────────────────────────────
module "dr" {
  source = "./modules/regional_stack"
  count  = var.enable_dr ? 1 : 0

  providers = { aws = aws.dr }

  name_prefix              = local.dr_name_prefix
  vpc_cidr                 = var.dr_vpc_cidr
  az_count                 = var.az_count
  single_nat_gateway       = true # standby: custo mínimo
  eks_cluster_version      = var.eks_cluster_version
  eks_node_instance_types  = var.dr_eks_node_instance_types
  eks_node_desired_size    = var.dr_eks_node_desired_size
  eks_node_min_size        = var.dr_eks_node_min_size
  eks_node_max_size        = var.dr_eks_node_max_size
  eks_public_access_cidrs  = var.eks_public_access_cidrs
  eks_admin_principal_arns = var.eks_admin_principal_arns
  dynamodb_table_arn       = local.dynamodb_arn_dr
  secrets_arn_pattern      = local.secrets_arn_dr
  resource_tags            = local.dr_tags

  depends_on = [module.dynamodb]
}

module "rds_replica" {
  source = "./modules/rds_replica"
  count  = var.enable_dr ? 1 : 0

  providers = { aws = aws.dr }

  name_prefix                = local.dr_name_prefix
  source_db_arn              = module.rds.instance_arn
  vpc_id                     = module.dr[0].vpc_id
  subnet_ids                 = module.dr[0].private_subnet_ids
  allowed_security_group_ids = [module.dr[0].cluster_security_group_id]
  instance_class             = var.rds_instance_class
}

# ── DNS failover (opcional) ──────────────────────────────────────────────────
module "dns_failover" {
  source = "./modules/dns_failover"
  count  = var.dns_failover != null && var.enable_dr ? 1 : 0

  zone_id          = var.dns_failover.zone_id
  record_name      = var.dns_failover.record_name
  primary_endpoint = var.dns_failover.primary_endpoint
  dr_endpoint      = var.dns_failover.dr_endpoint
}

# ── FinOps ───────────────────────────────────────────────────────────────────
module "budgets" {
  source = "./modules/budgets"

  name_prefix           = local.name_prefix
  monthly_limit_usd     = var.budget_monthly_limit_usd
  alert_emails          = var.budget_alert_emails
  filter_by_project_tag = var.budget_filter_by_project_tag
}

# ── CI/CD (OIDC, sem access keys) ────────────────────────────────────────────
module "github_oidc" {
  source = "./modules/github_oidc"

  name_prefix          = local.name_prefix
  github_org           = var.github_org
  repositories         = var.github_ci_repositories
  ecr_repository_arns  = module.ecr.repository_arns
  create_oidc_provider = var.create_github_oidc_provider
  cluster_name         = module.primary.cluster_name
}

# Helm/GitOps (metrics-server, ingress-nginx, external-secrets, ArgoCD, stack de
# observabilidade) são instalados por scripts/bootstrap-cluster.sh após o apply.
