# DR Runbook — Warm Standby (Opção B do desafio)

## Estratégia
| Camada | Mecanismo | RPO | Observação |
|---|---|---|---|
| Doações (RDS) | Read replica cross-region assíncrona | ~segundos (lag) — **meta ≤ 5 min** | promovida no failover |
| Voluntários (DynamoDB) | Global Table | ~1 s | ativo-ativo nativo |
| Credenciais | Secrets Manager replica | 0 | chaves `*_url_dr` já apontam para a replica |
| Imagens | ECR replication | minutos | mesmas tags nas duas regiões |
| Estado do cluster | GitOps (ArgoCD relê o Git) | 0 | sem backup de manifestos necessário |
| Fila SQS | Fila independente na região DR | eventos em voo na primária são perdidos | eventos são notificações; doação já está no banco |

**Meta (a validar no drill e registrar no PCN): RTO ≤ 30 min, RPO ≤ 5 min** para dados de doações.

## Subir o espelho (1 comando)
`make dr-up` (equivale a `terraform apply -var enable_dr=true`) e `scripts/bootstrap-cluster.sh dr`.

## Failover
1. Declarar incidente (ver fluxo ITSM).
2. `scripts/dr-failover.sh` — promove a replica e escala o node group.
3. ArgoCD do DR sincroniza os serviços (values DR: `*_url_dr`, fila/ECR da região DR).
4. DNS: automático se `dns_failover` estiver configurado; senão apontar para o NLB do DR.
5. Validar `GET /donations` e uma doação de teste; medir RTO (o script imprime o tempo).

## Failback
Recriar a primária como réplica do novo primário (`terraform` com `enable_dr` + novo `source_db_arn`) ou restaurar via snapshot; planejar janela. Após a promoção a replica deixa de ser replica — reexecute `terraform apply` com cuidado (revisar o plan: ele tentará recriar a réplica).

## Drill (evidência para o vídeo)
`scripts/dr-failover.sh --dry-run` mostra os passos sem executar; o drill completo deve ser feito fora do horário de pico.
