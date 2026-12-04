#!/usr/bin/env bash
# One-time bootstrap: install Argo CD with Helm, then hand control to Git.
set -euo pipefail

ARGOCD_CHART_VERSION="${ARGOCD_CHART_VERSION:-10.20.4}" # Argo CD v3.6.x
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

kubectl get nodes >/dev/null # fail fast if kubeconfig is not pointing at the cluster

helm repo add argo https://argoproj.github.io/argo-helm --force-update >/dev/null
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  --version "${ARGOCD_CHART_VERSION}" \
  --values "${here}/argocd-values.yaml" \
  --wait --timeout 10m

kubectl apply -f "${here}/../root.yaml"

echo
echo "Argo CD is up. UI:  kubectl -n argocd port-forward svc/argocd-server 8080:80"
echo "Admin password:    kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo"
