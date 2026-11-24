# Stack regional reutilizável: instanciada UMA vez para a região primária e
# (opcionalmente) outra vez, com provider alias, para a região de DR.
# É isso que permite subir o ambiente "espelho" com um único comando.

locals {
  cluster_name = "${var.name_prefix}-eks"
}

module "vpc" {
  source = "../vpc"

  name_prefix        = var.name_prefix
  vpc_cidr           = var.vpc_cidr
  az_count           = var.az_count
  single_nat_gateway = var.single_nat_gateway
  cluster_name       = local.cluster_name
}

module "eks" {
  source = "../eks"

  name_prefix          = var.name_prefix
  cluster_version      = var.eks_cluster_version
  private_subnet_ids   = module.vpc.private_subnet_ids
  node_instance_types  = var.eks_node_instance_types
  node_desired_size    = var.eks_node_desired_size
  node_min_size        = var.eks_node_min_size
  node_max_size        = var.eks_node_max_size
  node_disk_size       = var.eks_node_disk_size
  node_capacity_type   = var.eks_node_capacity_type
  public_access_cidrs  = var.eks_public_access_cidrs
  admin_principal_arns = var.eks_admin_principal_arns
  resource_tags        = var.resource_tags
}

module "sqs" {
  source = "../sqs"

  name_prefix   = var.name_prefix
  alarm_actions = var.sqs_alarm_actions
}

module "irsa" {
  source = "../irsa"

  name_prefix         = var.name_prefix
  oidc_provider_arn   = module.eks.oidc_provider_arn
  oidc_provider_url   = module.eks.oidc_provider_url
  sqs_queue_arn       = module.sqs.queue_arn
  dynamodb_table_arn  = var.dynamodb_table_arn
  secrets_arn_pattern = var.secrets_arn_pattern
}
