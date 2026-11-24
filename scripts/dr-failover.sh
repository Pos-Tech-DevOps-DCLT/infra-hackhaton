#!/usr/bin/env bash
# FAILOVER para a região de DR. Executar quando a região primária estiver indisponível.
#   scripts/dr-failover.sh            -> executa
#   scripts/dr-failover.sh --dry-run  -> só mostra os comandos
# Passos: (1) promove a read replica do RDS  (2) escala o node group do DR
#         (3) lembra de apontar o tráfego (Route 53 faz sozinho se dns_failover estiver ativo)
set -euo pipefail

DRY=""; [ "${1:-}" = "--dry-run" ] && DRY="echo [dry-run]"
TF_DIR="$(cd "$(dirname "$0")/../terraform" && pwd)"
DR="$(terraform -chdir="$TF_DIR" output -json dr)"
[ "$DR" = "null" ] && { echo "enable_dr=false: não há standby"; exit 1; }

REGION="$(jq -r .region <<<"$DR")"
CLUSTER="$(jq -r .cluster_name <<<"$DR")"
NODEGROUP="$(jq -r .node_group_name <<<"$DR")"
REPLICA="$(jq -r .rds_replica_identifier <<<"$DR")"
FAILOVER_NODES="${FAILOVER_NODES:-2}"

START=$(date +%s)
echo "==> [1/3] Promovendo read replica $REPLICA (RPO = lag de replicação no momento)"
$DRY aws rds promote-read-replica --region "$REGION" --db-instance-identifier "$REPLICA"
$DRY aws rds wait db-instance-available --region "$REGION" --db-instance-identifier "$REPLICA"

echo "==> [2/3] Escalando node group $NODEGROUP para $FAILOVER_NODES nós"
$DRY aws eks update-nodegroup-config --region "$REGION" --cluster-name "$CLUSTER" \
  --nodegroup-name "$NODEGROUP" --scaling-config "minSize=$FAILOVER_NODES,desiredSize=$FAILOVER_NODES,maxSize=6"

echo "==> [3/3] Aplicações: o ArgoCD do DR sincroniza o Git; os pods usam *_url_dr do Secrets Manager."
echo "         Se dns_failover não estiver ativo, aponte o DNS para o LB do ingress do DR."
echo "Tempo decorrido: $(( $(date +%s) - START ))s (RTO medido -> registrar no PCN)"
