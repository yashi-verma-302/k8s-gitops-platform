#!/usr/bin/env bash
# Quick post-deploy check: nodes, Argo CD apps, and the app over the ingress.
set -euo pipefail
export KUBECONFIG="${KUBECONFIG:-$(dirname "$0")/../kubeconfig}"

echo "== Nodes"
kubectl get nodes -o wide

echo "== Argo CD applications"
kubectl -n argocd get applications.argoproj.io \
  -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status

NODE_IP=$(kubectl get nodes -l node-role.kubernetes.io/worker \
  -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}')
NODE_IP=${NODE_IP:-$(terraform -chdir="$(dirname "$0")/../terraform/envs/dev" output -json worker_public_ips | jq -r '.[0]')}

echo "== App via Traefik (NodePort 30080) on $NODE_IP"
curl -fsS -H "Host: dev.inventory.local" "http://${NODE_IP}:30080/" && echo
curl -fsS -H "Host: dev.inventory.local" "http://${NODE_IP}:30080/api/items" && echo
echo "Smoke test passed"
