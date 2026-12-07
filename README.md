# infra-hackhaton — SolidaryTech (Hackathon Fase 5)

Infraestrutura como código (Terraform / AWS) dos microsserviços **ngo-service**, **donation-service** (hot path) e **volunteer-service**, com **DR Ativo-Passivo (Warm Standby)** `us-east-2 → us-west-2`.

## O que é criado

| Recurso | Primária (us-east-2) | DR standby (us-west-2) |
|---|---|---|
| VPC + subnets + NAT (1) + endpoints S3/DynamoDB | ✅ | ✅ |
| EKS 1.35 (nós `t3.large`) + add-ons + EBS CSI | 2 nós (2–5) | 1 nó (1–5), escala no failover |
| RDS PostgreSQL 16 (1 instância: `donation_db` + `ngo_db`) | ✅ (backup 7d) | **read replica** cross-region |
| DynamoDB `SolidaryTechVolunteers` | ✅ | **Global Table** (réplica) |
| SQS fila + DLQ + alarme | ✅ | ✅ (fila própria) |
| ECR (3 repos) | ✅ | replicação automática de imagens |
| Secrets Manager (credenciais RDS) | ✅ | réplica do secret |
| IRSA (donation→SQS, volunteer→DynamoDB, External Secrets) | ✅ | ✅ |
| Budgets + Anomaly Detection (FinOps) | ✅ (global) | |
| GitHub OIDC (CI → ECR, sem access keys) | ✅ (global) | |
| Route 53 failover (opcional) | ✅ | |

### Decisões de escopo (vs. infra-tc4)
- **1 RDS, não 3**: só 2 bancos lógicos são necessários (`ngo_db`, `donation_db`) → 1 instância.
- **Sem ElastiCache**: nenhum dos 3 serviços usa Redis (o README do desafio cita, o código não).
- **1 tabela DynamoDB** (apenas o volunteer-service usa). **1 fila SQS** (apenas o donation-service produz).
- Sem módulo de alerting/Lambda do tc4 (o desafio pede AIOps no APM, não relay próprio).

## Uso

```bash
# 0. Pré-requisitos: terraform >= 1.10, aws cli (credenciais com MFA), kubectl, helm, jq

# 1. State remoto (uma vez)
cd terraform/bootstrap && terraform init && terraform apply
terraform output -raw backend_hcl > ../backend.hcl        # ajuste se necessário

# 2. Infra
cd .. && cp terraform.tfvars.example terraform.tfvars      # preencha budget_alert_emails
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan && terraform apply tfplan       # (ou: make init plan apply)

# 3. Add-ons e GitOps em cada cluster
scripts/bootstrap-cluster.sh primary
scripts/bootstrap-cluster.sh dr
scripts/init-databases.sh primary                          # cria ngo_db + tabelas
```

### DR com 1 comando
```bash
make dr-up          # terraform apply -var enable_dr=true  (sobe/atualiza o espelho)
make dr-down        # desliga o standby para economizar
scripts/dr-failover.sh [--dry-run]   # promove replica + escala nós do DR
```
Detalhes e RTO/RPO: [docs/DR-RUNBOOK.md](docs/DR-RUNBOOK.md). Custos: [docs/FINOPS.md](docs/FINOPS.md). Diagrama: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## FinOps — política de tags
Todos os recursos herdam via `default_tags` (providers primário **e** DR) e o launch template dos nós:
`Project=SolidaryTech`, `Environment=Production`, `CostCenter=NGO-Core`, `ManagedBy=Terraform`, `Owner`, `DRRole=primary|standby`.
Evidência: `make tag-audit`.

## Layout
```
terraform/
  main.tf locals.tf providers.tf variables.tf outputs.tf
  bootstrap/            # bucket do state
  modules/
    regional_stack/     # vpc + eks + sqs + irsa  (instanciado 2x: primária e DR)
    vpc eks sqs irsa    # blocos do stack regional
    rds rds_replica dynamodb ecr
    budgets dns_failover github_oidc
scripts/                # bootstrap-cluster, init-databases, dr-up, dr-failover, finops-tag-audit
docs/
```
## GitOps (charts + ArgoCD)
```
charts/
  ngo-service/ donation-service/ volunteer-service/   # values.yaml (primária) + values-dr.yaml (DR)
  infrastructure/            # ClusterSecretStore (External Secrets -> Secrets Manager)
  observability-extras/      # SLOs/SLIs, regras de error budget/burn-rate, PodMonitor, dashboard SRE
argocd/
  applications-primary.yaml  # serviços + kube-prometheus-stack + loki + extras
  applications-dr.yaml       # idem, com values-dr.yaml
```
Fluxo após o `terraform apply`:
```bash
scripts/bootstrap-cluster.sh primary     # helm: ingress, autoscaler, external-secrets, argocd
scripts/configure-gitops.sh              # preenche ACCOUNT_ID, fila SQS e roles IRSA -> git commit/push
kubectl apply -f argocd/applications-primary.yaml    # única aplicação manual; o resto é GitOps
# DR: bootstrap-cluster.sh dr  +  kubectl apply -f argocd/applications-dr.yaml
```
Os repos `*-service-hackhaton` são cópias do código original; Dockerfile e pipeline (build → ECR → commit da tag em `charts/<svc>/values.yaml`) ficam com outro membro do grupo. O role OIDC do CI já é criado pelo Terraform (`github_ci_role_arn`).
Dashboard SRE: Grafana → *SRE — SLOs do donation-service (Error Budget)*. SLI/SLO/SLA, error budget e MTTR: [docs/SRE.md](docs/SRE.md). Ciclo de vida de incidentes: [docs/ITSM.md](docs/ITSM.md). Rightsizing: [docs/RIGHTSIZING.md](docs/RIGHTSIZING.md).
APM: OpenTelemetry Collector → New Relic (traces, métricas e logs) — setup da license key e validação em [docs/APM.md](docs/APM.md). AIOps (New Relic Applied Intelligence, via Terraform): [docs/AIOPS.md](docs/AIOPS.md).
