#!/usr/bin/env bash
# Evidência FinOps: lista recursos nas duas regiões que NÃO têm as tags obrigatórias.
# Uso: scripts/finops-tag-audit.sh [regiao ...]   (default: us-east-2 us-west-2)
set -euo pipefail
REGIONS=("${@:-us-east-2 us-west-2}"); read -ra REGIONS <<<"${REGIONS[*]}"
for R in "${REGIONS[@]}"; do
  echo "══ $R — recursos com Project=SolidaryTech"
  aws resourcegroupstaggingapi get-resources --region "$R" --tag-filters Key=Project,Values=SolidaryTech \
    --query 'ResourceTagMappingList[].[ResourceARN, Tags[?Key==`CostCenter`]|[0].Value, Tags[?Key==`Environment`]|[0].Value]' \
    --output table
  echo "══ $R — recursos SEM CostCenter (violação da política)"
  aws resourcegroupstaggingapi get-resources --region "$R" --tag-filters Key=Project,Values=SolidaryTech \
    --query 'ResourceTagMappingList[?!(Tags[?Key==`CostCenter`])].ResourceARN' --output text
done
