# Runbook: SLO burn

Alerts: `SLOFastBurn`, `SLOSlowBurn`, `SLOBudgetLeak`, `DedicatedErrorsSustained`

1. Check the tenant's Grafana dashboard: which endpoints return 5xx, since when.
2. Did a release just roll out? `kubectl rollout status deploy/app-api -n app-<tenant>` and `kubectl rollout history deploy/app-api -n app-<tenant>`.
   If yes, revert the release commit to the last good digest; Argo CD rolls the old version back.
3. Check dependencies: RDS and Redis CloudWatch alarms, `kubectl get pods -n app-<tenant>`.
4. If the cause is a bad release already at 100%: promote the previous digest (revert the release commit).
5. Never roll back a migration; fix forward or restore (see restore runbook).
