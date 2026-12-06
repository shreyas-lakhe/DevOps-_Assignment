# Runbook: queue backlog

Alert: `WorkerAtMaxReplicas`

1. Check queue length: `redis-cli LLEN <listName>` against the Redis endpoint.
2. Are workers crash-looping or stuck on long jobs? `kubectl logs -n app-<tenant> deploy/app-worker`.
3. Check Redis memory and the `Evictions` alarm; evicted keys mean lost jobs.
4. Raise `worker.maxReplicas` if the database can take more connections; otherwise fix the slow job first.
5. Do not scale workers in while jobs are running: the grace period is 90 s.
