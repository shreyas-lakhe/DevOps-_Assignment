#!/usr/bin/env bash
# Local target: kind cluster with the same platform and GitOps root as AWS.
# Needs: docker, kind, terraform, kubectl.
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
kubeconfig="$root/infra/provider/kind/kubeconfig-local"

echo "1/3 kind cluster with local Postgres and Redis"
(cd infra/provider/kind && terraform init && terraform apply -auto-approve)

echo "2/3 Platform"
(cd infra/platform && terraform init && terraform apply -auto-approve -var "kubeconfig_path=$kubeconfig")

echo "3/3 GitOps root application"
kubectl --kubeconfig "$kubeconfig" apply -f deploy/argocd/root.yaml
echo "Cluster ready: kubectl --kubeconfig $kubeconfig get nodes"
