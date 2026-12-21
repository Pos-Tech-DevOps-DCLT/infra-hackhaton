#!/usr/bin/env bash
# Preenche os placeholders dos charts (ACCOUNT_ID, URL da fila, ARNs das roles IRSA)
# com os outputs do Terraform. Rode após o apply e COMMITE o resultado (GitOps).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
tf() { terraform -chdir="$ROOT/terraform" output -json "$1"; }
P="$(tf primary)"; D="$(tf dr 2>/dev/null || echo "{}")"; DATA="$(tf data)"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"

sub() { # arquivo chave valor
  sed -i "s|$2|$3|g" "$1"
}
sub_all() { sed -i "s|$1|$2|g" "$ROOT"/charts/*/values.yaml "$ROOT"/charts/*/values-dr.yaml; }

sub_all ACCOUNT_ID "$ACCOUNT_ID"
sub_all SQS_QUEUE_URL_DR "$(jq -r '.sqs_queue_url // "n/a"' <<<"$D")"
sub_all SQS_QUEUE_URL "$(jq -r .sqs_queue_url <<<"$P")"
sub_all DONATION_ROLE_ARN_DR "$(jq -r '.donation_service_role_arn // "n/a"' <<<"$D")"
sub_all VOLUNTEER_ROLE_ARN_DR "$(jq -r '.volunteer_service_role_arn // "n/a"' <<<"$D")"
sub_all DONATION_ROLE_ARN "$(jq -r .donation_service_role_arn <<<"$P")"
sub_all VOLUNTEER_ROLE_ARN "$(jq -r .volunteer_service_role_arn <<<"$P")"
echo "Charts atualizados. Revise com 'git diff' e faça commit/push."
