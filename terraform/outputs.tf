output "primary" {
  description = "Recursos da região primária"
  value = {
    region                      = var.aws_region
    cluster_name                = module.primary.cluster_name
    node_group_name             = module.primary.node_group_name
    sqs_queue_url               = module.primary.sqs_queue_url
    sqs_dlq_url                 = module.primary.sqs_dlq_url
    donation_service_role_arn   = module.primary.donation_service_role_arn
    volunteer_service_role_arn  = module.primary.volunteer_service_role_arn
    external_secrets_role_arn   = module.primary.external_secrets_role_arn
    cluster_autoscaler_role_arn = module.primary.cluster_autoscaler_role_arn
  }
}

output "dr" {
  description = "Recursos da região de DR (null se enable_dr=false)"
  value = var.enable_dr ? {
    region                      = var.dr_region
    cluster_name                = module.dr[0].cluster_name
    node_group_name             = module.dr[0].node_group_name
    sqs_queue_url               = module.dr[0].sqs_queue_url
    sqs_dlq_url                 = module.dr[0].sqs_dlq_url
    donation_service_role_arn   = module.dr[0].donation_service_role_arn
    volunteer_service_role_arn  = module.dr[0].volunteer_service_role_arn
    external_secrets_role_arn   = module.dr[0].external_secrets_role_arn
    cluster_autoscaler_role_arn = module.dr[0].cluster_autoscaler_role_arn
    rds_replica_identifier      = module.rds_replica[0].identifier
  } : null
}

output "data" {
  description = "Dados compartilhados"
  value = {
    rds_instance_id      = module.rds.instance_id
    rds_address          = module.rds.address
    rds_secret_arn       = module.rds.secret_arn
    dynamodb_table_name  = module.dynamodb.table_name
    ecr_repository_urls  = module.ecr.repository_urls
    github_ci_role_arn   = module.github_oidc.role_arn
    rightsizing_role_arn = module.github_oidc.rightsizing_role_arn
  }
}

output "service_config" {
  description = "Valores para os ConfigMaps (GitOps) de cada serviço"
  value = {
    ngo-service = {
      PORT       = "8081"
      secret_key = "ngo_database_url -> DATABASE_URL"
    }
    donation-service = {
      PORT                 = "8082"
      AWS_REGION           = var.aws_region
      AWS_SQS_URL          = module.primary.sqs_queue_url
      secret_key           = "donation_database_url -> DATABASE_URL"
      irsa_role_annotation = module.primary.donation_service_role_arn
    }
    volunteer-service = {
      PORT                 = "8083"
      AWS_REGION           = var.aws_region
      AWS_DYNAMODB_TABLE   = module.dynamodb.table_name
      irsa_role_annotation = module.primary.volunteer_service_role_arn
    }
  }
}
