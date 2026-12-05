#!/usr/bin/env bash
# Prints the tenant files that get an AWS stack as a JSON array, for a CI matrix.
set -euo pipefail

cd "$(dirname "$0")/.."

for f in tenants/*.yaml; do
  if [[ "$(yq '.infra != null' "$f")" == "true" ]]; then
    basename "$f" .yaml
  fi
done | jq -R . | jq -sc .
