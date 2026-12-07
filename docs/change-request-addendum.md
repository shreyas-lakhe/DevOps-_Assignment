# Change request addendum: dedicated stack on a second cloud (US-West, failover US-East)

Status: DESCRIBED only. Nothing here has been built or run.

## Request

A second dedicated tenant stack on a different cloud, serving a US tenant from US-West with failover to US-East.
Cloud chosen: Azure (AKS), because the first cloud is AWS. The tenant name used below is `globex`.

## Design

| Layer | Primary: West US 2 | Standby: East US |
|---|---|---|
| Kubernetes | AKS, 3 zones, autoscaling node pools | AKS, same module, minimal warm capacity |
| Postgres | Flexible Server, zone-redundant HA | Cross-region read replica, promoted on failover |
| Redis | Managed Redis, zone-redundant | Empty instance, rebuilt on failover |
| Secrets | Key Vault, synced by External Secrets | Own Key Vault in the same region |
| Delivery | One Argo CD hub; the app deploys to both clusters from the same digest | Same |
| Traffic | Front Door with health probes; primary preferred | Receives traffic only after failover |

Two tenant files carry it: `tenants/globex-west.yaml` (primary) and `tenants/globex-east.yaml` (standby), both
`cloud: azure`, `residency: us`. The existing check in `scripts/validate-tenants.sh` already rejects a US tenant outside a US region.

## Failover

1. Alert on primary health (SLO burn plus failed health probes).
2. Promote the East US replica, switch the app secret to the promoted server, scale East US up.
3. Front Door shifts traffic; confirm the SLO dashboard, then reconcile the old primary as the new replica.

Targets: RPO up to 5 minutes (alert on replica lag), RTO 30 minutes with a rehearsed manual promotion.
Queue contents are not replicated, so in-flight and queued jobs at failover time can be lost unless producers retry;
this must be accepted or solved in the app, which we cannot change.

## What changes in the repository

- New `infra/provider/azure` with the same outputs contract as `provider/aws` (network, AKS, Postgres, Redis, secrets).
- `values-azure.yaml` for node selectors and storage classes; Auto Mode pools do not exist on AKS, so autoscaling uses the AKS autoscaler (or Karpenter on Azure).
- Workload identity replaces Pod Identity; a CI workflow with federated credentials replaces the AWS OIDC roles.
- DNS and TLS: Azure DNS and an Azure-managed certificate (or a Front Door managed certificate) replace Route 53 and ACM.
- Registry: an Azure Container Registry in each Azure region; the build pushes the same signed digest to ECR and ACR, and the Kyverno policy lists both registries.
- Prometheus rules, rolling update settings, Kyverno signing policy and the tenant ApplicationSet are unchanged.

## Risks

- Cross-region replication lag during a regional event breaks the RPO.
- A second cloud doubles the operational surface (IAM, networking, support) for one tenant.
- 99.95% for a single region is easier to defend than the failover story; state which one the SLA covers.
- Cost impact to be added to the cost model.
