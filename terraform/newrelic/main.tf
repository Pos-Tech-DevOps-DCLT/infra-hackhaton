# ═══════════════════════════════════════════════════════════════════════════
#  AIOps no New Relic (Applied Intelligence) para o donation-service
#
#  1. Condições BASELINE (anomalia): o New Relic aprende o comportamento normal
#     de cada Golden Metric (incluindo o padrão por horário) e alerta quando o
#     sinal foge dele — antes de o SLO ser quebrado.
#  2. Condição estática ligada ao SLO de latência (docs/SRE.md).
#  3. Policy com Issues: o Applied Intelligence correlaciona as violações num
#     único Issue (menos ruído, menor MTTA).
#  4. Workflow: todo Issue da policy notifica o destino (fluxo em docs/ITSM.md).
#
#  Fonte dos dados: spans OTel (Span) dos requests de servidor do serviço.
# ═══════════════════════════════════════════════════════════════════════════

locals {
  # Requisições HTTP recebidas pelo donation-service em produção.
  server_spans = "FROM Span WHERE service.name = '${var.service_name}' AND span.kind = 'server' AND deployment.environment = '${var.environment}'"
}

resource "newrelic_alert_policy" "donation" {
  name = "SolidaryTech — ${var.service_name} (AIOps)"
  # Um incidente por condição e entidade; o Applied Intelligence agrupa os
  # incidentes relacionados num Issue.
  incident_preference = "PER_CONDITION_AND_TARGET"
}

# ── 1. Anomalias (baseline) — uma por Golden Metric ──────────────────────────

resource "newrelic_nrql_alert_condition" "latency_anomaly" {
  policy_id   = newrelic_alert_policy.donation.id
  name        = "[Anomalia] ${var.service_name} — latência p95"
  description = "Latência p95 acima do padrão aprendido. Sinal precoce de quebra do SLO de latência (docs/SRE.md)."
  type        = "baseline"
  enabled     = true

  nrql {
    query = "SELECT percentile(duration.ms, 95) ${local.server_spans}"
  }

  # Só alerta para cima: ficar MAIS rápido que o normal não é problema.
  baseline_direction = "upper_only"

  critical {
    operator              = "above"
    threshold             = 3 # desvios padrão acima do baseline
    threshold_duration    = 300
    threshold_occurrences = "all"
  }
  warning {
    operator              = "above"
    threshold             = 2
    threshold_duration    = 300
    threshold_occurrences = "all"
  }

  aggregation_window           = 60
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  violation_time_limit_seconds = 86400
}

resource "newrelic_nrql_alert_condition" "throughput_anomaly" {
  policy_id   = newrelic_alert_policy.donation.id
  name        = "[Anomalia] ${var.service_name} — throughput"
  description = "Volume de requisições fora do padrão: queda (doações pararam de chegar) ou pico (campanha / ataque)."
  type        = "baseline"
  enabled     = true

  nrql {
    query = "SELECT count(*) ${local.server_spans}"
  }

  baseline_direction = "upper_and_lower"

  critical {
    operator              = "above"
    threshold             = 3
    threshold_duration    = 600
    threshold_occurrences = "all"
  }

  aggregation_window           = 60
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  violation_time_limit_seconds = 86400

  # Sem dados = 0 requisições (não "sem sinal"), para a queda entrar no baseline.
  fill_option = "static"
  fill_value  = 0

  # Perda total de sinal por 10 min = serviço fora ou sem tráfego algum.
  expiration_duration            = 600
  open_violation_on_expiration   = var.signal_loss_enabled
  close_violations_on_expiration = false
}

resource "newrelic_nrql_alert_condition" "error_rate_anomaly" {
  policy_id   = newrelic_alert_policy.donation.id
  name        = "[Anomalia] ${var.service_name} — taxa de erro"
  description = "Percentual de requisições com erro acima do padrão aprendido. Antecede o consumo acelerado do error budget."
  type        = "baseline"
  enabled     = true

  nrql {
    query = "SELECT percentage(count(*), WHERE otel.status_code = 'ERROR') ${local.server_spans}"
  }

  baseline_direction = "upper_only"

  critical {
    operator              = "above"
    threshold             = 3
    threshold_duration    = 300
    threshold_occurrences = "all"
  }

  aggregation_window           = 60
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  violation_time_limit_seconds = 86400
}

# ── 2. Guarda do SLO de latência (limite fixo) ───────────────────────────────

resource "newrelic_nrql_alert_condition" "latency_slo" {
  policy_id   = newrelic_alert_policy.donation.id
  name        = "[SLO] ${var.service_name} — p99 acima de ${var.latency_slo_ms} ms"
  description = "p99 acima do limite do SLO 2 (99% das requisições < ${var.latency_slo_ms} ms) por 10 min."
  type        = "static"
  enabled     = true

  nrql {
    query = "SELECT percentile(duration.ms, 99) ${local.server_spans}"
  }

  critical {
    operator              = "above"
    threshold             = var.latency_slo_ms
    threshold_duration    = 600
    threshold_occurrences = "all"
  }

  aggregation_window           = 60
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  violation_time_limit_seconds = 86400
}

# ── 3 e 4. Issue → Workflow → notificação ────────────────────────────────────

resource "newrelic_notification_destination" "email" {
  name = "SolidaryTech — plantão (e-mail)"
  type = "EMAIL"

  property {
    key   = "email"
    value = join(",", var.notification_emails)
  }
}

resource "newrelic_notification_channel" "email" {
  name           = "SolidaryTech — Issues do ${var.service_name}"
  type           = "EMAIL"
  destination_id = newrelic_notification_destination.email.id
  product        = "IINT" # Applied Intelligence (Workflows)

  property {
    key   = "subject"
    value = "[SolidaryTech] {{ priorityText }} — {{ issueTitle }}"
  }
}

resource "newrelic_workflow" "donation" {
  name                  = "SolidaryTech — ${var.service_name} → plantão"
  muting_rules_handling = "NOTIFY_ALL_ISSUES"

  issues_filter {
    name = "Issues da policy do ${var.service_name}"
    type = "FILTER"

    predicate {
      attribute = "labels.policyIds"
      operator  = "EXACTLY_MATCHES"
      values    = [newrelic_alert_policy.donation.id]
    }
  }

  # Sem "enrichments" (NRQL anexada à notificação): no plano gratuito o New
  # Relic recusa com MISSING_ENTITLEMENT. As Golden Metrics ficam no próprio
  # Issue e no dashboard SRE.
  destination {
    channel_id            = newrelic_notification_channel.email.id
    notification_triggers = ["ACTIVATED", "ACKNOWLEDGED", "CLOSED"]
  }
}
