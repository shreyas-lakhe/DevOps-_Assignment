# DevOps Assignment: Cloud-Agnostic, Zero-Downtime Deployment Platform

Automated platform that provisions infrastructure and deploys an application with zero downtime.
AWS (EKS Auto Mode) is the real-cloud target; kind is the local target.

## Honest status

Nothing in this repository has been applied or executed. The only check run is `terraform fmt`.
`terraform validate` could not run (provider downloads were blocked), and no cluster, pipeline or load test exists yet.

| Label | Meaning |
|---|---|
| RAN | Executed, evidence in `docs/evidence/` (none yet) |
| VALIDATED | Static check only (fmt, validate, lint) |
| WRITTEN | Code exists, never executed |
| DESCRIBED | Design only |

## Layout

```
infra/
  bootstrap/state/    State bucket, ECR repository and GitHub OIDC CI roles (plan, apply, ECR push, ECR read)   WRITTEN
  provider/aws/       VPC, EKS Auto Mode, RDS, ElastiCache, Secrets, Pod Identity, alarms, optional ACM certificate and Route 53 records, optional managed Argo CD   WRITTEN (fmt only)
  provider/kind/      kind cluster with local Postgres and Redis   WRITTEN
  platform/           Argo CD, Rollouts, KEDA, External Secrets, Kyverno, Prometheus, Alertmanager routing   WRITTEN
deploy/
  charts/app/         API canary, worker, KEDA scaling, PDBs, migration hook, SLO rules, optional ALB Ingress   WRITTEN
  argocd/             Root app and ApplicationSet (one app per tenant file)   WRITTEN
  releases/           Image digest per environment and ring   WRITTEN
  policies/           Kyverno: admit signed images only   WRITTEN
tenants/              One file per tenant; also drives the AWS stack   WRITTEN
tests/load/           k6: baseline, 15x peak, deploy-under-load   WRITTEN
scripts/              Bootstrap, SLO gate, tenant validation, restore test   WRITTEN
.github/workflows/    build, promote, fleet-rollout, validate, infra, drift   WRITTEN
docs/                 Architecture (md, diagram svg/png/drawio, docx via scripts/export-docs.py), cost model, runbooks, roadmap, change request addendum   DESCRIBED
review_disccussion.docx   Review preparation notes (architecture walkthrough and Q&A)
```

Not written yet: evidence (rollback, 15x run, restore test), which needs the stack running.

## How it fits together

- `provider/*` exposes the same outputs (database host, Redis endpoint, kubeconfig, secret ARNs).
  `platform/` and `deploy/` use only those, so they are identical on AWS and kind.
- Build once, scan, sign. Only the image digest is promoted: dev, staging, ring0 (shared), ring1 and ring2 (dedicated tenants).
  A failed ring stops the rollout and its change is reverted. Argo Rollouts aborts a bad canary on its own.
- Images live in one ECR repository per region (immutable tags, scan on push). Nodes pull with their IAM role, so there are no pull secrets;
  Kyverno verifies signatures in ECR using its own Pod Identity role (`provider/aws/ecr-access.tf`).
- GitOps pull: Argo CD applies `deploy/charts/app` for each file in `tenants/`.

## Quick start

AWS (account with admin access, empty):

```
scripts/bootstrap-aws.sh <state-bucket> <github-owner/repo> [tenant]
```

kind (needs Docker): `scripts/bootstrap-kind.sh`.

Before either: replace `REPLACE_ORG` in `deploy/argocd/*.yaml`, and set the real API CIDR in `tenants/shared.yaml`.

## Add a tenant (one reviewed change)

1. Copy `tenants/_template.yaml.example` to `tenants/<name>.yaml`; set `release: ring1` or `ring2`, region, residency. Optionally set `domainName` and `hostedZoneId` under `infra` for a public hostname.
2. Open a PR. `validate` checks required fields and that EU tenants stay in EU regions; `infra` plans the new stack.
3. After merge and approval the stack is applied and Argo CD deploys the app. Registering the new cluster in Argo CD is still manual (a known gap), which puts the 30-minute target at risk.

## CI setup (AWS)

1. The bootstrap creates the state bucket, the ECR repository and four OIDC roles: `ci-terraform-plan` (read-only), `ci-terraform-apply` (only for the `infra-apply` environment),
   `ci-ecr-push` (only from `main`, used by the build) and `ci-ecr-read` (only for the `staging` and `ring0` to `ring2` environments, used to verify signatures).
2. Repo variables: `AWS_REGION`, `TF_STATE_BUCKET`, `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN`, `AWS_ECR_PUSH_ROLE_ARN`, `AWS_ECR_READ_ROLE_ARN`,
   `ECR_REPOSITORY` (default `devops-assignment/app`), `INFRA_APPROVERS`.
   Secrets: `PROMETHEUS_URL`, `ARGOCD_SERVER`, `ARGOCD_AUTH_TOKEN`. GitHub environments: `infra-apply`, `staging`, `ring0` to `ring2`.
3. Merging an infra change opens an approval issue and applies only after an approver comments `approved`.
   `drift.yml` runs nightly and opens an issue on drift.

## Optional: public hostname with Route 53 and ACM

Set `domainName` and `hostedZoneId` under `infra:` in the tenant file. Without both, nothing below is created. The Route 53 hosted zone must already exist; this repo does not create it.

- `provider/aws/acm.tf` requests a DNS-validated ACM certificate in the stack's own region (so EU stacks stay in the EU); `route53.tf` creates the validation records.
  The certificate ARN is the output `api_certificate_arn`.
- The ApplicationSet turns the Ingress on for any tenant with `domainName` and passes it as `ingress.host`; the chart redirects HTTP to HTTPS and health-checks `/readyz`.
  The load balancer finds the ACM certificate by host; set `ingress.certificateArn` (the output above) to pin it instead.
- The ALB is created by the cluster from that Ingress, so the alias is a second change: once the Ingress has an address, add it as `albDnsName` in the tenant file;
  the infra workflow then creates the alias record for `domainName`.
- EKS Auto Mode needs an IngressClass; `terraform output -raw auto_mode_manifests` (applied by the bootstrap) creates `alb` with its IngressClassParams.
- Unverified: ACM discovery by host, every `alb.ingress.kubernetes.io` annotation under Auto Mode, and the `dig` template function in the ApplicationSet.
  If the certificate is not picked up, set `ingress.certificateArn` explicitly.

## Optional: managed Argo CD on AWS

Needs IAM Identity Center. Set `enable_argocd_capability`, `idc_instance_arn` and `argocd_admin_group_id` in the tenant stack,
then `kubectl create namespace argocd`, apply `terraform output -raw argocd_cluster_secret`, and run the platform stack with `-var install_argocd=false`.
Registering the cluster by ARN as `in-cluster` is unverified.

## Alert notifications

Alertmanager routes `critical` to PagerDuty and `warning` to Slack, grouped by tenant. Create the receiver secret outside git
(on AWS, sync it from Secrets Manager) and apply the platform stack with `-var alertmanager_receivers_secret=alertmanager-receivers`:

```
kubectl -n monitoring create secret generic alertmanager-receivers \
  --from-literal=pagerduty-routing-key=... --from-literal=slack-webhook-url=...
```

Without the variable, alerts fire but nothing is sent. CloudWatch alarms for RDS and Redis go to an SNS topic (`alarm_emails`).

## Tests

- `PROFILE=baseline|peak|deploy BASE_URL=... k6 run tests/load/load.js` (set `JOB_PATH` to add 20,000 jobs/hour).
- `scripts/restore-test.sh <rds-id> <namespace>`: point-in-time restore, data check, prints RTO, deletes the instance.

## Assumptions to confirm

- The app exposes `http_requests_total{status}` and `http_request_duration_seconds_bucket` on `/metrics`.
- The same image runs as a worker with the argument `worker`; the app source and Dockerfile are in `app/`.
- Redis does not need TLS (`redis_transit_encryption` is false); the queue is a Redis list named `jobs`.
- Migrations are expand-only so the old version keeps working during a rollout; breaking ones need a two-release split.
- Rollouts, KEDA and Kyverno chart value names and the `rollout_info` metric were written from memory.
- Kyverno's ECR support (`imageRegistryCredentials.helpers: [AWS]`) and the admission controller service account name `kyverno-admission-controller` are unverified.
- The `dev` tenant runs on kind, whose nodes cannot pull from ECR without credentials: use `kind load docker-image` or an ECR pull secret there.
- The Ingress annotations target the AWS load balancer integration; some may not apply under EKS Auto Mode, and the IngressClassParams fields used are from memory.

## Not portable

- EKS Auto Mode (compute, load balancing and block storage are AWS-managed); kind uses plain nodes
- IAM and workload identity (EKS Pod Identity vs other clouds)
- Managed Postgres and Redis (RDS and ElastiCache vs in-cluster on kind)
- Secrets backend (Secrets Manager vs local), load balancer and DNS integration, storage classes
- CloudWatch alarms, ECR, Route 53, ACM and the managed Argo CD capability

## Known risks

- Canary weights are replica-based, so 5% is approximate at low replica counts until a traffic router is added.
- The CI apply role is administrator; scope it down before real use.
- Queue contents are not replicated across regions.
