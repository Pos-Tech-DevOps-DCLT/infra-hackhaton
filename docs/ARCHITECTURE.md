# Arquitetura — DR Ativo-Passivo

```mermaid
flowchart LR
  U[Doadores / ONGs] --> R53[Route 53<br/>failover health check]
  R53 -->|ativo| LB1[NLB ingress-nginx<br/>us-east-1]
  R53 -.->|failover| LB2[NLB ingress-nginx<br/>us-west-2]

  subgraph P[us-east-1 — ATIVO]
    LB1 --> EKS1[EKS: ngo / donation / volunteer]
    EKS1 --> RDS1[(RDS PostgreSQL<br/>ngo_db + donation_db)]
    EKS1 --> SQS1[[SQS + DLQ]]
    EKS1 --> DDB1[(DynamoDB)]
  end
  subgraph D[us-west-2 — STANDBY]
    LB2 --> EKS2[EKS: 1 nó, escala no failover]
    EKS2 --> RDS2[(RDS read replica)]
    EKS2 --> SQS2[[SQS + DLQ]]
    EKS2 --> DDB2[(DynamoDB réplica)]
  end
  RDS1 == replicação assíncrona ==> RDS2
  DDB1 <== Global Table ==> DDB2
  ECR[(ECR)] == replicação ==> ECR2[(ECR DR)]
  GIT[(Git / ArgoCD)] --> EKS1
  GIT --> EKS2
```

Fluxo de doação: `POST /donations` → donation-service grava no PostgreSQL (síncrono) → publica evento no SQS (assíncrono, best effort).
