variable "account_id" {
  description = "ID da conta New Relic"
  type        = number
}

variable "service_name" {
  description = "service.name (OTEL_SERVICE_NAME) do serviço monitorado"
  type        = string
  default     = "donation-service"
}

variable "environment" {
  description = "deployment.environment dos dados considerados (exclui testes locais, ex.: local-e2e)"
  type        = string
  default     = "production"
}

variable "notification_emails" {
  description = "E-mails que recebem os Issues do Applied Intelligence"
  type        = list(string)
}

variable "latency_slo_ms" {
  description = "Limite do SLO de latência (docs/SRE.md: 99% das requisições abaixo de 500 ms)"
  type        = number
  default     = 500
}

variable "signal_loss_enabled" {
  description = "Abre violação quando o donation-service para de enviar dados por 10 min (desligue enquanto a infra estiver pausada)"
  type        = bool
  default     = true
}
