# Architecture

Cloud-agnostic, automated, zero-downtime deployment platform. AWS (EKS Auto Mode) is the real-cloud target, kind is the local one.
Status: designed and written, not yet run. See the README for what exists. Figures below are targets or estimates unless marked measured (none are).

## 1. Diagram

```mermaid
flowchart LR
  dev[Developer PR] --> gh[GitHub: tenants, releases, charts]
  gh --> ci[Actions: build, scan, sign by digest]
  ci --> reg[(ECR)]
  ci -->|digest PR/commit| gh
  gh --> argo[Argo CD hub]

  subgraph stack[One stack per tenant: shared or dedicated, one region]
    direction LR
    user([Clients]) --> alb[ALB]
    alb --> api[API Rollout: canary]
    api --> pg[(Postgres Multi-AZ)]
    api --> redis[(Redis queue)]
    redis --> worker[Worker: rolling]
    worker --> pg
    keda[KEDA] -.queue depth, CPU.-> worker
    keda -.CPU.-> api
    prom[Prometheus] --> am[Alertmanager]
    esm[External Secrets] --> sm[(Secrets Manager)]
  end

  argo -->|ApplicationSet per tenant file| stack
  prom -->|analysis metrics| api
```

Layers: `provider` (network, Kubernetes, databases, secrets: AWS or kind), `platform` (Argo CD, Rollouts, KEDA, External Secrets, Kyverno, Prometheus), `app` (Helm chart). Only the provider layer is cloud specific.
A tenant is one file in `tenants/`; it creates an infrastructure stack (if it has an `infra` section) and an Argo CD application. EU tenants are checked by CI to be in an EU region, and each stack keeps its data, logs and metrics in its own region.
A rendered copy of this diagram is in `docs/architecture-diagram.png` (source `docs/architecture-diagram.svg`); the whole document is also exported as `docs/architecture.docx` by `scripts/export-docs.py`.

### Tenants

A tenant is a customer workload kept apart from others. Two models are supported: **shared** (many tenants on one stack, 99.9 percent) and **dedicated** (own VPC, cluster, database and Redis, 99.95 percent). Each tenant is one file in `tenants/` with its release ring, cloud, cluster, region, residency and, for a stack, an `infra` section.

1. **Onboard:** copy the template to `tenants/<name>.yaml` and open a PR. CI rejects missing fields, an EU tenant outside the EU, and an API open to `0.0.0.0/0`; the infra workflow plans the new stack.
2. **Provision:** after approval the stack is applied from the same Terraform template as every other stack; Argo CD creates the application from the same file.
3. **Release:** the tenant receives new digests in its ring (shared first, then ring1, ring2) and is alerted on with its own SLO target.
4. **Offboard:** delete the file; the application is pruned, and the stack is destroyed by an explicit reviewed change because the database is deletion-protected.

The file is the single source of truth, so infrastructure, deployment, SLO targets and residency checks cannot drift apart. Adding a dedicated tenant's cluster to Argo CD is still manual.

## 2. Decisions and rejected alternatives

| # | Decision | Why | Rejected |
|---|---|---|---|
| 1 | Terraform/OpenTofu in three layers (provider, platform, app) | One tool for both clouds, plan review, remote state, drift detection with `plan -detailed-exitcode` | Pulumi (extra runtime, no gain here); Crossplane (a control plane to run and debug before any app runs) |
| 2 | EKS Auto Mode on AWS, plain nodes on kind | AWS runs compute, load balancing and storage; node pools scale on pod demand, which fits 15x; matches what the team already runs | Managed node groups plus Karpenter (more to build and defend); ECS/Fargate (not portable to kind, no Argo Rollouts) |
| 3 | GitOps pull with Argo CD | Cluster credentials stay in the cluster, drift is visible and self-healed, one hub deploys many tenants | Push from CI (CI holds cluster credentials, no drift correction); Flux (no rollout analysis ecosystem we already use) |
| 4 | API: canary 5, 25, 50, 100 percent gated on 5xx rate and p95. Worker: rolling with 90 s grace | A canary limits blast radius with real traffic; the worker has no traffic to split, only jobs to drain | Blue/green for the API (doubles capacity at peak and does not help a shared database); rolling only for the API (no metric gate before full rollout) |
| 5 | Migrations: expand/contract, run once in a pre-sync job; the app also migrates on startup but finds nothing to do | The app cannot be changed and old and new versions share the database during a rollout | Migrating only at startup (races between pods, no ordering before traffic); a maintenance window (violates zero downtime) |
| 6 | Dedicated tenant = its own VPC, cluster, database and Redis from the same template; shared tenants share one stack | A dedicated tenant needs its own failure domain for 99.95% and clean data isolation; one template keeps them identical | Namespace per tenant only (shared database and blast radius); cluster per tenant on a shared database (still one data failure domain) |
| 7 | KEDA: workers scale on Redis queue depth, API on CPU, fast up and slow down | Queue depth is the real demand signal for workers; slow scale-in protects running 60 s jobs | CPU-only HPA for workers (lags the queue); scheduled scaling (cannot follow an unplanned peak) |
| 8 | Secrets in Secrets Manager, synced by External Secrets; Pod Identity, no static keys | Rotation and audit outside git; the RDS master password never touches state | SOPS or sealed secrets in git (key management, harder rotation); static IAM keys (leak risk) |
| 9 | Prometheus and Alertmanager for service SLOs; CloudWatch alarms for RDS and ElastiCache | One alerting path for the app, plus visibility into managed services Prometheus cannot see | CloudWatch only (not portable, weak per-tenant SLO math); an exporter for everything (another component to run) |
| 10 | Build once, scan, sign by digest, promote the same digest, admit only signed images (Kyverno) | What is tested is what runs; tags can move, digests cannot | Rebuild per environment; promoting tags |
| 11 | Images in one ECR repository per region (immutable tags, scan on push), pushed from CI by OIDC | Nodes pull with their IAM role (no pull secrets), no internet or rate-limit dependency during a 15x scale-out, images stay in-region; about $1.50 per month | GHCR (needs a pull secret if private, external dependency at peak); Docker Hub (rate limits); a repository per stack (duplicates images, breaks one digest everywhere) |

## 3. Zero downtime

- **Shutdown:** API has a 15 s `preStop` sleep and 60 s grace; worker has 90 s so a 60 s job can finish; readiness gates traffic; PodDisruptionBudgets protect both during node expiry (Auto Mode replaces nodes within 21 days).
- **Probes:** startup probe allows 5 minutes (the app migrates at startup), then liveness and readiness.
- **Rollout:** canary at 5, 25, 50 percent with 3-minute pauses; a continuous analysis aborts on 5xx above 1 percent or p95 above 0.4 s; abort leaves the stable version serving.
- **Order:** shared stack first (ring0), then dedicated tenants in rings (ring1, ring2), then regions; a failed ring stops the rollout and its commit is reverted.
- **Database:** migrations must be expand-only. After a migration there is no rollback of the schema: fix forward, or restore (point-in-time restore script included).

## 4. Capacity and limits (to be measured)

Assumptions: one API pod serves about 100 req/s within p95 400 ms; a worker pod runs 4 jobs at once; jobs take their 60 s worst case; API connection pool 10; worker 2 connections.

| Item | Baseline | Peak (15x) |
|---|---|---|
| API requests | 150 req/s, 3 pods | 2,250 req/s, about 23 pods |
| Jobs | 20,000 per hour is 5.6 per second; by Little's law 5.6 x 60 s is about 333 running at worst | about 84 worker pods |
| Compute | about 5 nodes of 2 vCPU | about 27 to 30 nodes of 2 vCPU (0.5 vCPU requests) |
| Postgres connections | 3 x 10 + 2 x 2 = 34 | 23 x 10 + 84 x 2 = about 400 |
| Postgres ceiling | `db.m6g.large` allows about 900 connections; alarm at 700 | add PgBouncer above that |

Scale-up path to 15x: KEDA polls every 15 s; replicas may double every 15 s (3, 6, 12, 24); Auto Mode adds nodes for pending pods; new pods start fast because migrations are already applied. The target is under 5 minutes end to end; this is unmeasured and the 15x test must prove it. Scale-in waits 5 minutes and removes at most 2 workers per minute.

## 5. Operations

- **SLOs:** 99.9 percent shared, 99.95 percent dedicated. Multi-window burn-rate alerts per tenant (14.4x over 1 h and 5 m, 6x over 6 h and 30 m, 1x over 3 d and 6 h), p95 above 0.4 s, worker autoscaler at its ceiling, rollout degraded. Each alert links to a runbook.
- **Visibility:** every series carries a tenant label; Alertmanager groups and routes by tenant and severity.
- **Backups:** RDS automated backups with point-in-time restore; `scripts/restore-test.sh` measures RTO and the restorable lag. Redis snapshots are kept but the queue is treated as short-lived.
- **Drift:** nightly `terraform plan` per stack; a non-empty plan opens an issue.

## 6. Top 5 risks

| # | Risk | Mitigation | Residual |
|---|---|---|---|
| 1 | A non-backward-compatible migration breaks old pods during a canary, and schema rollback is impossible | Expand-only rule, two-release split for breaking changes, pre-sync migration job, restore test | Needs a CI check that classifies migrations; not built |
| 2 | Scale-up slower than 5 minutes, or database connections exhausted at 15x | KEDA fast scale-up, Auto Mode, connection alarm, PgBouncer plan | Unmeasured until the load test runs |
| 3 | EU data leaves the EU through logs, metrics, backups, replicas or failover | Region guard in Terraform, CI check on tenant files, per-region observability, no cross-region replicas for EU | Third-party tools (Slack, PagerDuty) receive alert text; keep payloads free of tenant data |
| 4 | Assumptions about the black-box app are wrong (metric names, worker entry point, SIGTERM handling, Redis TLS) | Listed in the README; first week verifies each | Rollout gates are blind until metric names are confirmed |
| 5 | The control plane is a single point of compromise: GitHub, the CI apply role (administrator) and unsigned or unreviewed changes | OIDC without stored keys, approval issue before apply, signed images only, rings halt on failure | Scope the apply role down; protect `main` with required reviews |

## 7. Built versus described

Written but never run: all Terraform, the Helm chart, workflows, scripts and load tests. Described only: the Azure stack in the change request addendum, Gateway API traffic routing (canary weights are replica-based until then), automatic registration of a new tenant cluster in Argo CD (manual today, so the 30-minute new-tenant target is at risk). Costs are in `docs/cost-model.md`.
