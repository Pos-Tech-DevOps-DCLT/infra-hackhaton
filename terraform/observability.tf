# ── Observabilidade: chave de ingestão do New Relic (APM) ────────────────────
# O Terraform cria só o segredo (o "cofre"), replicado para a região de DR
# como as credenciais do RDS. O VALOR é gravado uma única vez fora do
# Terraform, para a chave não ficar no Git nem no state:
#
#   aws secretsmanager put-secret-value --region us-east-2 \
#     --secret-id solidarytech/newrelic/license-key \
#     --secret-string '{"license_key":"<INGEST - LICENSE key>"}'
#
# O External Secrets Operator (permissão em solidarytech/*) entrega a chave ao
# OTel Collector via ExternalSecret (charts/observability-extras).
resource "aws_secretsmanager_secret" "newrelic_license" {
  name                    = "${var.project_name}/newrelic/license-key"
  description             = "INGEST - LICENSE key do New Relic, usada pelo OTel Collector"
  recovery_window_in_days = 0

  dynamic "replica" {
    for_each = var.enable_dr ? [var.dr_region] : []
    content {
      region = replica.value
    }
  }
}

output "newrelic_license_secret_name" {
  description = "Segredo onde gravar a license key do New Relic (ver observability.tf)"
  value       = aws_secretsmanager_secret.newrelic_license.name
}
