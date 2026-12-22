#!/usr/bin/env bash
# Instala os add-ons base no cluster (uma vez por cluster) e entrega o resto ao ArgoCD.
# Uso: scripts/bootstrap-cluster.sh primary|dr
set -euo pipefail

TARGET="${1:?uso: $0 primary|dr}"
TF_DIR="$(cd "$(dirname "$0")/../terraform" && pwd)"
OUT="$(terraform -chdir="$TF_DIR" output -json "$([ "$TARGET" = dr ] && echo dr || echo primary)")"
REGION="$(jq -r .region <<<"$OUT")"
CLUSTER="$(jq -r .cluster_name <<<"$OUT")"
AUTOSCALER_ROLE="$(jq -r .cluster_autoscaler_role_arn <<<"$OUT")"
ESO_ROLE="$(jq -r .external_secrets_role_arn <<<"$OUT")"

aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"

helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo add autoscaler https://kubernetes.github.io/autoscaler
helm repo add external-secrets https://charts.external-secrets.io
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update

# Rightsizing precisa de métricas: metrics-server (kubectl top / HPA)
helm upgrade --install metrics-server metrics-server/metrics-server -n kube-system

# metrics-per-undefined-host: os Ingress não declaram host (acesso pelo DNS do NLB). Sem a flag,
# o controller (>= v1.10) descarta as métricas dessas requisições e os SLIs do donation-service ficam vazios.
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx -n ingress-nginx --create-namespace \
  --set controller.service.type=LoadBalancer --set controller.metrics.enabled=true \
  --set-string controller.extraArgs.metrics-per-undefined-host=true \
  --set controller.service.annotations."service\.beta\.kubernetes\.io/aws-load-balancer-type"=nlb

helm upgrade --install cluster-autoscaler autoscaler/cluster-autoscaler -n kube-system \
  --set autoDiscovery.clusterName="$CLUSTER" --set awsRegion="$REGION" \
  --set rbac.serviceAccount.name=cluster-autoscaler \
  --set rbac.serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$AUTOSCALER_ROLE"

helm upgrade --install external-secrets external-secrets/external-secrets -n external-secrets --create-namespace \
  --set serviceAccount.name=external-secrets \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$ESO_ROLE"

helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace

echo
echo "Cluster $CLUSTER ($REGION) pronto para GitOps."
echo "Senha inicial do ArgoCD:"
echo "  kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
echo "Próximo: scripts/configure-gitops.sh (commit) e kubectl apply -f argocd/applications-$TARGET.yaml"
