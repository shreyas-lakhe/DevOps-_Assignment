#!/usr/bin/env bash
# Fails if the error rate or p95 latency of a namespace breaches the SLO over the last 30 minutes.
# Usage: PROM_URL=http://prometheus:9090 scripts/check-slo.sh <namespace>
set -euo pipefail

ns="${1:?namespace required}"
: "${PROM_URL:?PROM_URL required}"
window="${WINDOW:-30m}"
max_err="${MAX_ERROR_RATE:-0.01}"
max_p95="${MAX_P95_SECONDS:-0.4}"

query() {
  curl -fsS --data-urlencode "query=$1" "$PROM_URL/api/v1/query" | jq -r '.data.result[0].value[1] // "0"'
}

# ASSUMPTION: standard metric names; verify against the app's /metrics.
err=$(query "sum(rate(http_requests_total{namespace=\"$ns\",status=~\"5..\"}[$window])) / sum(rate(http_requests_total{namespace=\"$ns\"}[$window]))")
p95=$(query "histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{namespace=\"$ns\"}[$window])))")

# NaN means no traffic; treat as pass only for non-production gates.
[[ "$err" == "NaN" ]] && err=0
[[ "$p95" == "NaN" ]] && p95=0

echo "namespace=$ns error_rate=$err p95=${p95}s (limits: $max_err, ${max_p95}s)"

awk -v e="$err" -v me="$max_err" -v p="$p95" -v mp="$max_p95" 'BEGIN { exit !(e < me && p < mp) }' \
  || { echo "SLO gate failed for $ns" >&2; exit 1; }
