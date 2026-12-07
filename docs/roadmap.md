# 90-day roadmap

Everything below is a plan. Status of the repository today is in the README.

## Days 1-30: prove the core on one stack

- Run the bootstrap (kind first, then AWS shared stack in eu-west-1); fix what real `plan` and `apply` surface.
- Confirm the app facts the repo assumes: metric names, the worker entry point, routes for load tests, TLS to Redis.
- Run the pipeline end to end: build, scan, sign, dev, staging, ring0; capture evidence for a bad release that rolls back.
- Load tests at baseline and 15x; tune autoscaling and the database connection ceiling; confirm scale-up under 5 minutes.
- First restore test with measured RTO and RPO. Alertmanager receivers live.

## Days 31-60: tenants and operations

- Add a canary stage (Argo Rollouts with Gateway API traffic routing) so each step is gated on metrics inside a cluster.
- Onboard the first dedicated tenants in ring1 from a single reviewed change; measure time to ready.
- Automate registering a tenant cluster in Argo CD as part of the stack apply.
- Verify the public endpoint on a real cluster (ACM discovery, Auto Mode annotations) and automate the Route 53 alias step so `albDnsName` need not be added by hand.
- Per-tenant Grafana dashboards, SLO reporting, on-call rotation and runbook drills.
- Tighten IAM: scope the CI apply role down from administrator; add Kyverno policies beyond image signing.

## Days 61-90: scale-out and resilience

- Second region for EU tenants within the EU; regional failover rehearsed.
- Second cloud provider layer (see the change request addendum) behind the same tenant file.
- Registry per region: ECR repository in each additional region with replication; ACR for a second cloud.
- Cost review against the budget with real usage; right-size node pools and database classes.
- Game day: node loss, zone loss, Redis failover, bad migration; update the risk register.
- Decide on managed Argo CD versus self-hosted per environment.
