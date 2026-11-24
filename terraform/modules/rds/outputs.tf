output "instance_arn" { value = aws_db_instance.main.arn }
output "instance_id" { value = aws_db_instance.main.identifier }
output "address" { value = aws_db_instance.main.address }
output "secret_arn" { value = aws_secretsmanager_secret.rds.arn }
output "security_group_id" { value = aws_security_group.rds.id }
