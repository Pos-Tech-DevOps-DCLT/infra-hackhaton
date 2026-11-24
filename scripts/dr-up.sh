#!/usr/bin/env bash
# Sobe o ambiente espelho (warm standby) na região de DR com UM comando.
set -euo pipefail
cd "$(dirname "$0")/../terraform"
terraform apply -var enable_dr=true "$@"
echo "Standby criado. Rode: scripts/bootstrap-cluster.sh dr"
