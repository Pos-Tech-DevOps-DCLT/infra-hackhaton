# APM — OpenTelemetry Collector + New Relic

Os 3 serviços são instrumentados com OpenTelemetry (PRs `feat/otel-instrumentation`
nos repos `*-service-hackhaton`) e enviam traces, métricas e logs via OTLP para o
Collector do cluster (`otel-collector.monitoring.svc.cluster.local:4318`, já
configurado nos charts).

```
donation / ngo / volunteer ──OTLP/HTTP──▶ otel-collector (monitoring)
                                            ├─ traces            ─▶ New Relic (APM, Distributed Tracing, Service Map)
                                            ├─ metrics           ─▶ Prometheus :8889 (ServiceMonitor) ─▶ Grafana
                                            ├─ metrics/newrelic  ─▶ New Relic (golden metrics, base do AIOps)
                                            └─ logs              ─▶ New Relic (correlacionados por trace_id)
stdout dos containers ──promtail──▶ Loki (sem duplicação: o Collector não manda logs ao Loki)
```

| Peça | Onde |
|---|---|
| Collector (Application do ArgoCD, modo deployment) | `argocd/applications-primary.yaml` e `applications-dr.yaml` |
| Segredo da license key (replicado para o DR) | `terraform/observability.tf` → `solidarytech/newrelic/license-key` |
| ExternalSecret → Secret `newrelic-license` | `charts/observability-extras/templates/newrelic-externalsecret.yaml` |

## Ligar (uma vez, depois do `terraform apply`)

Gravar a **INGEST - LICENSE** key do New Relic no segredo criado pelo Terraform
(o valor nunca vai para o Git nem para o state):

```bash
aws secretsmanager put-secret-value --region us-east-2 \
  --secret-id solidarytech/newrelic/license-key \
  --secret-string '{"license_key":"<INGEST - LICENSE key>"}'
```

A réplica em `us-west-2` recebe o valor automaticamente. O External Secrets
cria o Secret em até 1h (`refreshInterval`); para não esperar:

```bash
kubectl -n monitoring annotate externalsecret newrelic-license force-sync=$(date +%s) --overwrite
kubectl -n monitoring rollout restart deploy/otel-collector
```

Sem o segredo, o Collector sobe normalmente (a env é `optional`) e o Prometheus
continua recebendo métricas; só o envio ao New Relic falha com 403.

## Validar

```bash
kubectl -n monitoring get externalsecret newrelic-license      # SecretSynced
kubectl -n monitoring logs deploy/otel-collector | grep -iE "Exporting failed|Status Code 40"   # vazio = ok
```

No New Relic: **APM & Services** mostra `donation-service`, `ngo-service` e
`volunteer-service`; em **Traces → POST /donations** o trace tem o span HTTP, o
`INSERT` no Postgres e o `donation-events publish` (SQS).

```sql
FROM Span SELECT count(*) FACET service.name, name SINCE 30 minutes ago
```

## Como foi validado (sem cluster)

- `helm template` do chart `opentelemetry-collector` 0.174.0 + `otelcol validate`
  (contrib 0.161.0), primário e DR.
- Ponta a ponta local: imagens dos 3 serviços pelos templates de CI + Postgres +
  esta config do Collector (sem `k8sattributes`) → traces, métricas e logs no
  New Relic e métricas no exporter Prometheus, sem erros de export.
