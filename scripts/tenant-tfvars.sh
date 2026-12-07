#!/usr/bin/env bash
# Prints the Terraform variables (JSON) for one tenant's AWS stack.
# Usage: scripts/tenant-tfvars.sh <tenant-name> > stack.tfvars.json
set -euo pipefail

cd "$(dirname "$0")/.."
tenant="${1:?tenant name required}"
file="tenants/${tenant}.yaml"

# Dedicated tenants get their own, uniquely named stack.
if [[ "$(yq '.dedicated' "$file")" == "true" ]]; then
  stack="tenant-${tenant}"
else
  stack="${tenant}"
fi

STACK="$stack" yq -o=json '{
  "name": strenv(STACK),
  "region": .region,
  "data_residency": .residency,
  "api_allowed_cidrs": .infra.apiAllowedCidrs,
  "domain_name": .infra.domainName,
  "hosted_zone_id": .infra.hostedZoneId,
  "alb_dns_name": .infra.albDnsName,
  "tags": .infra.tags
}' "$file"
