# SRE — SLIs, SLOs, SLA e MTTR do donation-service

O donation-service é o caminho crítico (*hot path*) da SolidaryTech: se ele falha,
a doação não acontece. Por isso os objetivos de confiabilidade são definidos para
ele, medidos na borda (ingress-nginx), onde o doador sente o serviço.

| Implementação | Onde |
|---|---|
| SLIs, error budget e alertas de burn rate (PrometheusRule) | `charts/observability-extras/templates/slo-rules.yaml` |
| Alvos dos SLOs | `charts/observability-extras/values.yaml` (`slo:`) |
| Dashboard SRE | Grafana → *SRE — SLOs do donation-service (Error Budget)* |
| Traces, logs e AIOps | New Relic (ver [APM.md](APM.md)) |

## 1. SLIs (Service Level Indicators)

Os dois SLIs vêm das Golden Metrics **Erros** e **Latência**. Ambos são calculados
sobre as requisições da rota `/donations` no ingress-nginx, então valem mesmo que
a aplicação esteja fora do ar (nesse caso o ingress responde 5xx e o SLI cai).

| SLI | Golden Metric | Definição | Recording rule |
|---|---|---|---|
| **SLI 1 — Disponibilidade** | Erros | Proporção de requisições **sem** resposta 5xx | `sli:donation:error_ratio_<janela>` (fração com erro) |
| **SLI 2 — Latência** | Latência | Proporção de requisições respondidas em **menos de 500 ms** | `sli:donation:slow_ratio_<janela>` (fração acima de 500 ms) |

```promql
# SLI 1 — fração de requisições com erro (5xx)
sum(rate(nginx_ingress_controller_requests{exported_namespace="donation-service",service="donation-service",status=~"5.."}[30d]))
/ sum(rate(nginx_ingress_controller_requests{exported_namespace="donation-service",service="donation-service"}[30d]))

# SLI 2 — fração de requisições acima de 500 ms
1 - ( sum(rate(nginx_ingress_controller_request_duration_seconds_bucket{exported_namespace="donation-service",service="donation-service",le="0.5"}[30d]))
    / sum(rate(nginx_ingress_controller_request_duration_seconds_count{exported_namespace="donation-service",service="donation-service"}[30d])) )
```

As outras duas Golden Metrics, **Tráfego** (`sli:donation:rps_5m`) e **Saturação**
(CPU do donation-service contra o limit), aparecem no dashboard SRE como contexto,
mas não têm SLO.

## 2. SLOs (Service Level Objectives)

Janela móvel de **30 dias**.

| SLO | Alvo | Error budget (30 dias) |
|---|---|---|
| **SLO 1 — Disponibilidade** | **99,9%** das requisições sem 5xx | 0,1% das requisições — equivale a **~43 min** de indisponibilidade total no mês |
| **SLO 2 — Latência** | **99%** das requisições em menos de 500 ms | 1% das requisições pode passar de 500 ms |

**Por que esses valores:** 99,9% é o padrão de mercado para um fluxo de pagamento e
cabe numa arquitetura com 2+ réplicas, HPA e DR em warm standby. Um alvo maior
(99,99% = ~4 min/mês) exigiria ativo-ativo multirregião, fora do orçamento de uma
ONG (ver [FINOPS.md](FINOPS.md)). 500 ms é o tempo em que um formulário de doação
ainda parece instantâneo para o doador.

## 3. SLA (Service Level Agreement) com as ONGs parceiras

O SLA é o **compromisso externo** e fica propositalmente abaixo do SLO: a diferença
é a margem da equipe para agir antes de quebrar a promessa.

| Item | Compromisso |
|---|---|
| Disponibilidade mensal da API de doações | **99,5%** (SLI 1 medido no mês civil) |
| Comunicação de incidente que afete doações (SEV1) | Aviso às ONGs em até **30 min** do início |
| Relatório pós-incidente | Post-mortem resumido em até **5 dias úteis** |
| Janelas de manutenção | Anunciadas com **48 h** de antecedência, fora de campanhas |
| Se o SLA for descumprido | Relatório de causa e plano de ação; prioridade total da equipe em confiabilidade no mês seguinte |

Como a SolidaryTech é sem fins lucrativos, o SLA não prevê crédito financeiro. A
contrapartida é transparência e prioridade de correção.

**Hierarquia:** SLO interno 99,9% → SLA com ONGs 99,5%.

## 4. Error budget

```promql
slo:donation:error_budget_remaining:availability   # 1 = intacto, 0 = esgotado, < 0 = estourado
slo:donation:error_budget_remaining:latency
```

### Alertas de burn rate (Google SRE Workbook, multijanela)

| Alerta | Condição | Significado | Severidade |
|---|---|---|---|
| `DonationErrorBudgetFastBurn` | erro em 1h **e** em 5m > 14,4 × (1 − 99,9%) | consome **2% do budget em 1 h**; esgota em ~2 dias | critical |
| `DonationErrorBudgetSlowBurn` | erro em 6h **e** em 30m > 6 × (1 − 99,9%) | consome **5% do budget em 6 h**; esgota em ~5 dias | warning |
| `DonationLatencySLOBreach` | > 6% das requisições acima de 500 ms em 1h | SLO de latência em risco | warning |
| `DonationServiceDown` | nenhuma réplica disponível por 1 min | indisponibilidade total | critical |

A janela curta (5m/30m) evita alertas que continuam disparando depois que o
problema já passou; a longa (1h/6h) evita disparo por picos isolados.

### Política de uso do error budget

| Budget restante (30 dias) | O que a equipe faz |
|---|---|
| **> 50%** | Deploys normais pelo pipeline |
| **25% a 50%** | Deploys só com revisão extra; mudanças arriscadas adiadas |
| **< 25%** | Congelamento de novas funcionalidades; só correções de confiabilidade |
| **Esgotado (≤ 0)** | Congelamento até o budget se recuperar + post-mortem obrigatório |

## 5. Como a stack reduz o MTTR

O MTTR (*Mean Time To Recovery*) é a soma de quatro etapas. Cada peça da stack
ataca uma delas:

| Etapa | O que mede | Como a stack reduz |
|---|---|---|
| **Detectar** (MTTD) | do início da falha ao alerta | Alertas de burn rate avaliados a cada 30 s; `DonationServiceDown` em 1 min; AIOps do New Relic detecta anomalias de latência e throughput **antes** de o SLO quebrar; o SLI medido no ingress capta até a falha total do serviço |
| **Reconhecer** (MTTA) | do alerta a alguém trabalhando | Issues do New Relic agrupam alertas relacionados (menos ruído); Workflows notificam o canal de incidentes e o plantão automaticamente ([ITSM.md](ITSM.md)) |
| **Investigar** | do reconhecimento à causa | Dashboard SRE mostra qual Golden Metric degradou; Distributed Tracing mostra a etapa lenta ou com erro (HTTP → Postgres → SQS); logs correlacionados ao trace pelo `trace_id` eliminam a busca manual pod a pod |
| **Recuperar** | da causa à normalidade | **Automático:** liveness/readiness reiniciam pods com problema, HPA (2–10 réplicas) absorve picos, PDB mantém réplicas em manutenções, ArgoCD `selfHeal` desfaz mudanças manuais no cluster. **Com um comando:** rollback por `git revert` (ArgoCD reaplica a versão anterior), failover para a região de DR (`scripts/dr-failover.sh`, meta RTO ≤ 30 min) |

### Antes e depois (metas, a confirmar no drill)

Cenário: um deploy introduz erro 5xx em 20% das doações.

| Etapa | Sem a stack (Fase 4: "6 h até os usuários avisarem") | Com a stack (meta) |
|---|---|---|
| Detectar | horas (reclamação de doadores) | ≤ 3 min (`FastBurn`: 2 min de `for` + avaliação) |
| Reconhecer | ? | ≤ 5 min (Workflow → plantão) |
| Investigar | horas (logs espalhados por pods) | ≤ 10 min (trace mostra a versão e a etapa com erro) |
| Recuperar | ? | ≤ 5 min (`git revert` → ArgoCD sincroniza) |
| **MTTR** | **horas** | **≤ 25 min** |

### Medições reais

| Incidente | Detectar (MTTD) | Reconhecer (MTTA) | Investigar + recuperar | **MTTR** | Fonte da detecção |
|---|---|---|---|---|---|
| [22/12 — latência do `GET /donations`](postmortems/2026-12-22-latencia-get-donations.md) (SEV2, real) | ~11 min | — | ~6 min | **~17 min** | Dashboard SRE (SLO 2 em 92,6%) |
| [22/12 — teste: donation-service fora](postmortems/2026-12-22-teste-donation-service-fora.md) (SEV1, game day) | **1m47s** (Prometheus) · 12m14s (New Relic) | ~64 min | ~5,5 min | **1h22m** | `DonationServiceDown` / Issue CRITICAL do AIOps + e-mail |

**Leitura dos números:**
- **Detectar está dentro da meta** (≤ 3 min): o Prometheus pegou a queda total em
  1m47s, e o AIOps abriu Issue com e-mail em 12 min.
- **Reconhecer é o gargalo.** No teste, ~78% do MTTR (64 de 82 min) foi espera entre o alerta e alguém
  agir. O Alertmanager está com receiver nulo e o New Relic notifica só por e-mail.
- **Investigar + recuperar ficou dentro da meta** (≤ 15 min), mesmo com uma primeira
  mitigação errada (o ArgoCD não restaura réplicas gerenciadas pelo HPA).
- Sem o tempo de reconhecimento, o MTTR do teste seria de **~18 min**, abaixo da meta
  de 25 min. As ações corretivas (canal de plantão e runbook) atacam justamente isso.
