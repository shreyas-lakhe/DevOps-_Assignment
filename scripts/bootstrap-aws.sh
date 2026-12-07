#!/usr/bin/env bash
# Empty AWS account to a running platform, no console steps.
# Usage: scripts/bootstrap-aws.sh <state-bucket-name> <github-owner/repo> [tenant]
# Needs: aws (logged in), terraform, kubectl, yq, jq. The bootstrap stack keeps local state.
set -euo pipefail

bucket="${1:?state bucket name required}"
repo="${2:?github owner/repo required}"
tenant="${3:-shared}"

cd "$(dirname "$0")/.."
root="$PWD"
vars="$(mktemp --suffix=.tfvars.json)"
trap 'rm -f "$vars"' EXIT

"$root/scripts/validate-tenants.sh"
"$root/scripts/tenant-tfvars.sh" "$tenant" > "$vars"
region="$(jq -r .region "$vars")"
stack="$(jq -r .name "$vars")"

echo "1/5 State bucket and CI roles"
(cd infra/bootstrap/state && terraform init && terraform apply -var "region=$region" -var "bucket_name=$bucket" -var "github_repository=$repo" -var "tags=$(jq -c '.tags // {}' "$vars")")

echo "2/5 Provider stack $stack"
cd infra/provider/aws
terraform init \
  -backend-config="bucket=$bucket" -backend-config="key=$stack/provider-aws.tfstate" \
  -backend-config="region=$region" -backend-config="use_lockfile=true" -backend-config="encrypt=true"
terraform apply -var-file="$vars"

echo "3/5 Kubeconfig and Auto Mode node pools"
eval "$(terraform output -raw kubeconfig_command)"
terraform output -raw auto_mode_manifests | kubectl apply -f -

echo "4/5 Platform (Argo CD, KEDA, External Secrets, Kyverno, Prometheus)"
cd "$root/infra/platform"
terraform init
terraform apply -var "kubeconfig_path=$HOME/.kube/config"

echo "5/5 GitOps root application"
kubectl apply -f "$root/deploy/argocd/root.yaml"
echo "Done. Set the repo variables listed in the README to enable the CI workflows."
