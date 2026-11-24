# Rightsizing de Pods (requests/limits)

Valores iniciais (em `charts/*/values.yaml`), calibrados pelo perfil de cada runtime:

| Serviço | Runtime | requests (cpu/mem) | limits (cpu/mem) | HPA |
|---|---|---|---|---|
| ngo-service | Flask + gunicorn | 50m / 128Mi | 300m / 256Mi | 2–4 @70% CPU |
| donation-service | Go (hot path) | 100m / 64Mi | 500m / 192Mi | 2–10 @60% CPU |
| volunteer-service | Flask + boto3 | 50m / 128Mi | 300m / 256Mi | 2–4 @70% CPU |

**Processo de ajuste (evidência para o relatório):**
1. Rodar o teste de carga e observar uso real: `kubectl top pods -A` e, no Grafana, `container_cpu_usage_seconds_total` / `container_memory_working_set_bytes`.
2. Regra: `requests` ≈ P50–P90 do uso; `limits` ≈ 2–3× o P99 (memória) — CPU com limit folgado para absorver picos.
3. Alterar o `values.yaml`, abrir PR; o ArgoCD aplica. Registrar antes/depois no relatório (colar o `kubectl top` e print do Grafana).

> Os números acima são o ponto de partida; **substitua pelos medidos** após o teste de carga.
