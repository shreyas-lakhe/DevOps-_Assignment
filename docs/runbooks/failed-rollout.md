# Runbook: failed rollout

Alert: `RolloutDegraded`

1. The canary was aborted and the stable version is still serving. Confirm: `kubectl argo rollouts get rollout app-api -n app-<tenant>`.
2. See why the analysis failed: `kubectl get analysisrun -n app-<tenant>` and describe the latest.
3. If the migration job failed, check its logs; migrations must stay expand-only.
4. Fix forward with a new build, or revert the release commit to the last good digest.
5. In fleet rollouts, the workflow stops at the failed ring; later rings are untouched.
