# Runbook: latency

Alert: `P95LatencyHigh`

1. Compare p95 against traffic: is the API autoscaler at `maxReplicas`? `kubectl get scaledobject -n app-<tenant>`.
2. Check Postgres: connections near `max_connections`, CPU, slow queries.
3. Check for node scale-up delay: pending pods mean nodes are still being provisioned.
4. If CPU-bound and capped: raise `api.maxReplicas` in the chart values (PR).
