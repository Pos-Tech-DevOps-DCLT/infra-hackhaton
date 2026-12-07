# AIOps — New Relic Applied Intelligence

Detecção **preditiva** de incidentes no donation-service: o New Relic aprende o
comportamento normal de cada Golden Metric (incluindo o padrão por horário) e
abre um Issue quando o sinal foge dele, antes de o SLO ser quebrado
([SRE.md](SRE.md)). O Issue segue o fluxo de [ITSM.md](ITSM.md).

Tudo é configurado como código em [`terraform/newrelic/`](../terraform/newrelic/),
uma raiz Terraform separada da infra AWS, com o próprio state.

| Recurso | Tipo | Detecta |
|---|---|---|
| `[Anomalia] latência p95` | baseline, só para cima | lentidão fora do padrão (sinal precoce do SLO de latência) |
| `[Anomalia] throughput` | baseline, para cima e para baixo | queda de doações (ou serviço sem tráfego) e picos de campanha |
| `[Anomalia] taxa de erro` | baseline, só para cima | aumento de falhas (antecede o consumo do error budget) |
| `[SLO] p99 acima de 500 ms` | estática | violação do SLO 2 por 10 min |
| Policy `SolidaryTech — donation-service (AIOps)` | `PER_CONDITION_AND_TARGET` | o Applied Intelligence correlaciona as violações num **Issue** |
| Workflow `donation-service → plantão` | Issue → e-mail | notifica ao abrir, reconhecer e fechar o Issue |

Fonte dos dados: spans OTel de servidor do donation-service
(`FROM Span WHERE service.name = 'donation-service' AND span.kind = 'server'`),
só de `deployment.environment = 'production'`, para os testes locais não
contaminarem o baseline.

## Aplicar

```bash
cd terraform/newrelic
cp terraform.tfvars.example terraform.tfvars   # account_id e e-mails
export NEW_RELIC_API_KEY=NRAK-...               # User key (API Keys → Create a key → User)
terraform init && terraform apply
```

`signal_loss_enabled = false` enquanto a infra estiver pausada (sem isso, a
condição de throughput abre violação a cada 10 min sem dados). Ao subir a infra:
`terraform apply -var signal_loss_enabled=true`.

## Limites do plano gratuito

- **Enriquecimento de notificações** (NRQL anexada ao Issue) é recusado com
  `MISSING_ENTITLEMENT`; o workflow notifica sem ele.
- As condições baseline precisam de **algumas horas de tráfego** para aprender o
  normal. Na janela de demonstração: subir a infra, deixar tráfego contínuo e só
  então provocar a anomalia.

## Demonstração (vídeo / relatório)

1. Infra no ar + gerador de tráfego por algumas horas (aprendizado do baseline).
2. Provocar a anomalia: latência ou erro no donation-service (ex.: parar o banco).
3. Evidências: condição em violação → **Issue** em *Alerts → Issues & activity* →
   e-mail do workflow recebido.
