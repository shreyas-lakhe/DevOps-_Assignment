#!/usr/bin/env bash
# Guards every tenant file: required fields, unique names, and EU residency.
set -euo pipefail

cd "$(dirname "$0")/.."
status=0
declare -A seen

fail() { echo "ERROR: $1" >&2; status=1; }

for f in tenants/*.yaml; do
  name=$(yq '.name' "$f")
  [[ "$name" == "$(basename "$f" .yaml)" ]] || fail "$f: name must match the file name"
  [[ -z "${seen[$name]:-}" ]] || fail "$f: duplicate tenant name $name"
  seen[$name]=1

  for key in release cloud cluster region residency; do
    [[ "$(yq ".$key // \"\"" "$f")" != "" ]] || fail "$f: missing $key"
  done

  residency=$(yq '.residency' "$f")
  region=$(yq '.region' "$f")

  if [[ "$(yq '.infra != null' "$f")" == "true" ]]; then
    [[ "$(yq '.infra.apiAllowedCidrs | length' "$f")" -gt 0 ]] || fail "$f: infra.apiAllowedCidrs must not be empty"
    [[ "$(yq '.infra.apiAllowedCidrs[] | select(. == "0.0.0.0/0")' "$f")" == "" ]] || fail "$f: the Kubernetes API must not be open to 0.0.0.0/0"

    domain=$(yq '.infra.domainName // ""' "$f")
    zone=$(yq '.infra.hostedZoneId // ""' "$f")
    alb=$(yq '.infra.albDnsName // ""' "$f")
    [[ -z "$domain" && -z "$zone" ]] || [[ -n "$domain" && -n "$zone" ]] || fail "$f: infra.domainName and infra.hostedZoneId go together"
    [[ -z "$alb" || -n "$domain" ]] || fail "$f: infra.albDnsName needs infra.domainName and infra.hostedZoneId"
    for tag in cost_center owner environment; do
      [[ -n "$(yq ".infra.tags.$tag // \"\"" "$f")" ]] || fail "$f: infra.tags.$tag is required"
    done
  fi
  case "$residency" in
    eu) [[ "$region" == eu-* || "$region" == europe-* || "$region" == *europe ]] \
          || fail "$f: EU tenant must run in an EU region, got $region" ;;
    us) [[ "$region" == us-* || "$region" == eastus* || "$region" == westus* || "$region" == centralus* ]] \
          || fail "$f: US tenant must run in a US region, got $region" ;;
    *) fail "$f: residency must be eu or us" ;;
  esac
done

exit $status
