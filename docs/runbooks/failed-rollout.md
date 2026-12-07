# Runbook: failed rollout

Alert: `RolloutDegraded`

1. New pods are not becoming ready, so the rolling update stalled and the old pods are still serving. Confirm: `kubectl rollout status deploy/app-api -n app-<tenant>` and `kubectl get pods -n app-<tenant>`.
2. See why: `kubectl describe pod` and `kubectl logs` of a new pod, and the Deployment conditions (`ProgressDeadlineExceeded`).
3. If the migration job failed, check its logs; migrations must stay expand-only.
4. The promote and fleet-rollout workflows revert the release commit on failure; if that did not run, revert it by hand to the last good digest.
5. In fleet rollouts, the workflow stops at the failed ring; later rings are untouched.
