# UMA instância PostgreSQL hospeda ngo_db e donation_db (os serviços já usam
# databases separados). Evita pagar 2 instâncias; o isolamento é lógico.
# Para o donation-service (hot path) o isolamento por instância pode ser
# reavaliado se a carga justificar (ver docs/FINOPS.md).

resource "aws_db_subnet_group" "main" {
  name       = "${var.name_prefix}-rds"
  subnet_ids = var.subnet_ids
  tags       = { Name = "${var.name_prefix}-rds-subnet-group" }
}

resource "aws_security_group" "rds" {
  name        = "${var.name_prefix}-rds-sg"
  description = "PostgreSQL acessivel somente pelos nos do EKS"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name_prefix}-rds-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "from_eks" {
  count                        = length(var.allowed_security_group_ids)
  security_group_id            = aws_security_group.rds.id
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "PostgreSQL a partir do EKS"
}

resource "aws_db_parameter_group" "postgres" {
  name_prefix = "${var.name_prefix}-pg-"
  family      = "postgres${split(".", var.engine_version)[0]}"

  parameter {
    name  = "log_connections"
    value = "1"
  }
  parameter {
    name  = "log_min_duration_statement"
    value = "500" # queries lentas (>500ms) aparecem nos logs -> Loki/APM
  }

  lifecycle { create_before_destroy = true }
}

resource "random_password" "master" {
  length  = 24
  special = false # senha entra em DATABASE_URL; evita caracteres que exigem URL-encode
}

resource "aws_db_instance" "main" {
  identifier     = "${var.name_prefix}-postgres"
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage > 0 ? var.max_allocated_storage : null
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name  = var.donation_db_name
  username = var.master_username
  password = random_password.master.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  parameter_group_name   = aws_db_parameter_group.postgres.name

  multi_az                = var.multi_az
  publicly_accessible     = false
  backup_retention_period = var.backup_retention_period
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:04:30-Mon:05:30"
  copy_tags_to_snapshot   = true

  performance_insights_enabled = true
  deletion_protection          = false # demo/hackathon; em produção real: true
  skip_final_snapshot          = true

  auto_minor_version_upgrade = true
  lifecycle { ignore_changes = [engine_version] }

  tags = { Name = "${var.name_prefix}-postgres" }
}

# ── Credenciais no Secrets Manager (replicadas para a região de DR) ──────────
resource "aws_secretsmanager_secret" "rds" {
  name                    = "${var.project_name}/rds/postgres"
  description             = "Credenciais do PostgreSQL (ngo_db + donation_db)"
  recovery_window_in_days = 0

  dynamic "replica" {
    for_each = var.dr_region == "" ? [] : [var.dr_region]
    content {
      region = replica.value
    }
  }
}

locals {
  creds = "${var.master_username}:${random_password.master.result}"
}

resource "aws_secretsmanager_secret_version" "rds" {
  secret_id = aws_secretsmanager_secret.rds.id
  secret_string = jsonencode({
    username = var.master_username
    password = random_password.master.result
    host     = aws_db_instance.main.address
    host_dr  = var.dr_host
    port     = aws_db_instance.main.port
    engine   = "postgres"
    # Prontas para virar DATABASE_URL via External Secrets
    donation_database_url    = "postgres://${local.creds}@${aws_db_instance.main.address}:5432/${var.donation_db_name}?sslmode=require"
    ngo_database_url         = "postgres://${local.creds}@${aws_db_instance.main.address}:5432/${var.ngo_db_name}?sslmode=require"
    donation_database_url_dr = var.dr_host == "" ? "" : "postgres://${local.creds}@${var.dr_host}:5432/${var.donation_db_name}?sslmode=require"
    ngo_database_url_dr      = var.dr_host == "" ? "" : "postgres://${local.creds}@${var.dr_host}:5432/${var.ngo_db_name}?sslmode=require"
  })
}
