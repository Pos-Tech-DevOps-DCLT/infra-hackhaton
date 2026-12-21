# Read replica cross-region (standby do banco de doações).
# Em failover: `aws rds promote-read-replica` (scripts/dr-failover.sh) -> vira primário gravável.

# Replica criptografada cross-region exige uma KMS key da região de destino.
data "aws_kms_key" "rds" {
  key_id = "alias/aws/rds"
}

resource "aws_db_subnet_group" "main" {
  name       = "${var.name_prefix}-rds"
  subnet_ids = var.subnet_ids
  tags       = { Name = "${var.name_prefix}-rds-subnet-group" }
}

resource "aws_security_group" "rds" {
  name        = "${var.name_prefix}-rds-sg"
  description = "PostgreSQL replica acessivel somente pelos nos do EKS DR"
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
}

resource "aws_db_instance" "replica" {
  identifier          = "${var.name_prefix}-postgres-replica"
  replicate_source_db = var.source_db_arn
  instance_class      = var.instance_class

  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = data.aws_kms_key.rds.arn

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  multi_az                   = false
  publicly_accessible        = false
  backup_retention_period    = 0
  skip_final_snapshot        = true
  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = true

  lifecycle { ignore_changes = [engine_version] }

  tags = { Name = "${var.name_prefix}-postgres-replica" }
}
