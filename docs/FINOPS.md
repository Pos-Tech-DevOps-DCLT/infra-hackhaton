# FinOps — Forecast mensal (estimativa)

> Estimativa com preços on-demand us-east-1/us-west-2 (730 h/mês). **Validar** com AWS Pricing Calculator / Cost Explorer após o primeiro mês; os valores reais variam.

| Item | Primária | DR standby |
|---|---:|---:|
| EKS control plane | 73 | 73 |
| Nós t3.large (2 / 1) | 122 | 61 |
| NAT Gateway (1 por região, sem dados) | 33 | 33 |
| RDS db.t3.small + 20 GB gp3 | 27 | 27 (replica) |
| NLB ingress | 16 | 16 |
| EBS dos nós + PVCs observabilidade | ~10 | ~5 |
| DynamoDB, SQS, ECR, Secrets, Logs | ~8 | ~4 |
| **Subtotal** | **~US$ 290** | **~US$ 220** |
| **Total com DR** | **~US$ 510 / mês** | |
| Total sem DR (`enable_dr=false`) | ~US$ 290 / mês | |

## Otimizações aplicadas no código
- 1 RDS em vez de 3; sem ElastiCache (não utilizado).
- NAT único + VPC endpoints gratuitos (S3/DynamoDB) reduzem tráfego tarifado.
- DynamoDB e SQS sob demanda (pagam por uso). ECR com lifecycle (retém 15 imagens).
- Standby enxuto: 1 nó, sem Multi-AZ, sem backups na réplica; `make dr-down` desliga tudo.
- Budget mensal com alertas 50/80/100% (forecast) + detecção de anomalia por serviço.

## Recomendações nativas (pelo menos uma exigida)
1. **Compute Savings Plans / Reserved Instances (1 ano)** para os 2 nós primários e RDS: ~30–40% de economia na parte estável (~US$ 55–70/mês).
2. **Spot** para o node group do standby (`eks_node_capacity_type = "SPOT"`) – economia ~60% nos nós DR.
3. **Rightsizing**: usar `kubectl top` / Prometheus (metrics-server é instalado) para calibrar `requests/limits` nos charts e reduzir `t3.large` → `t3.medium` se a utilização ficar < 40%.
4. Produção real: `rds_multi_az=true` (+~US$ 27) e `single_nat_gateway=false` (+~US$ 33 por NAT adicional) — trade-off disponibilidade × custo.

## Tags (evidência)
`make tag-audit` lista recursos por `Project/CostCenter/Environment` e acusa violações. Para filtrar custos por tag no Cost Explorer, ative `Project`, `Environment`, `CostCenter` como *cost allocation tags* (Billing → leva até 24 h) e depois `budget_filter_by_project_tag = true`.
