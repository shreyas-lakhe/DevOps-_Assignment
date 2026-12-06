# Cost model

Estimates, not a quote. Prices are approximate public on-demand list prices for eu-west-1 recalled from memory and not verified;
check them in the AWS Pricing Calculator before relying on any number. A month is 730 hours. Amounts are USD per month.

## Assumptions

- One instance type for nodes: m6i.large-class, about $0.107 per hour ($78 per month). EKS Auto Mode adds a fee of roughly 12 percent on top of the instance price.
- The stated load (150 req/s, 15x peak, 20,000 jobs per hour) is the platform total. The shared stack carries most of it; each dedicated tenant carries about a quarter of the shared peak.
- Peak is modelled pessimistically: four hours a day, every day of the month.
- Database `db.m6g.large` Multi-AZ, cache `cache.m6g.large` with 2 nodes, 3 NAT gateways per production stack (one per zone, for 99.9 and 99.95 percent).

## One production stack, steady state

| Item | Shared | Dedicated |
|---|---|---|
| EKS control plane ($0.10 per hour) | 73 | 73 |
| Compute incl. Auto Mode fee (5 nodes shared, 4 dedicated) | 437 | 349 |
| Observability node (Prometheus, Grafana, Alertmanager) | 90 | 90 |
| RDS Postgres Multi-AZ, 50 GB | 270 | 270 |
| ElastiCache Redis, 2 nodes | 218 | 218 |
| NAT gateways (3) and processing | 130 | 130 |
| Load balancer | 40 | 40 |
| Data transfer, logs (EKS audit), alarms, secrets, KMS, volumes | 95 | 40 |
| **Total** | **about 1,350** | **about 1,210** |

Staging (one small stack: single NAT, single-AZ database, small cache): about 500. Dev runs on kind locally: 0.

**Account-level, per region (not per stack):** one ECR repository shared by all tenants in the region. Storage at about $0.10 per GB-month, an assumed 500 MB image and about 30 builds kept (90 artifacts with signatures) is about 2 per region; pulls from nodes in the same region are free. Optional: a customer-managed KMS key (about 1) and cross-region replication for DR (about 2 plus about $0.02 per GB transferred). Fleet totals below move by a few dollars at most, so they are left unrounded.

**DNS and TLS (optional, per stack):** ACM public certificates are free and renew automatically. Route 53 records for the stack's hostname cost about $0.40 per million queries, and alias records to the ALB are free; the hosted zone (about $0.50 per month) already exists and is shared. Together well under 1 per stack. The ALB itself is the Load balancer line above, so the fleet totals do not change.

## Peak month uplift (four hours a day)

| Item | Shared | Dedicated |
|---|---|---|
| Extra nodes while scaled out (about 23 for shared, 5 for dedicated) | +330 | +80 |
| Response data transfer out (about 40 GB per hour at peak, $0.09 per GB) | +430 | +100 |
| Database one size up (`db.m6g.xlarge`, Multi-AZ) | +270 | 0 |
| **Uplift** | **about +1,050** | **about +200** |

Peak totals: shared about 2,400; each dedicated about 1,410.

## Fleet totals against the budget

Total = shared + staging + N dedicated tenants.

| Dedicated tenants N | Steady | Budget 9,000 | Peak | Budget 16,000 |
|---|---|---|---|---|
| 3 | 5,480 | fits | 7,130 | fits |
| 5 | 7,900 | fits | 9,950 | fits |
| 6 | 9,110 | just over | 11,360 | fits |
| 10 | 13,950 | over | 17,000 | over |

Steady = 1,350 + 500 + 1,210 N. Peak = 2,400 + 500 + 1,410 N.
**Recommendation:** commit to 5 dedicated tenants inside the budget. A sixth needs one of the levers below.

## Levers to reduce cost

- Compute Savings Plan on the steady node baseline: roughly 20 to 30 percent off the EC2 portion (the Auto Mode fee is not discounted).
- Spot for the worker node pool (already allowed in the NodePool): roughly 60 to 70 percent off worker nodes; jobs must tolerate a restart.
- RDS reserved instances for steady databases: roughly 30 to 40 percent.
- Smaller database and cache classes for small tenants (a `db.m6g.medium` Multi-AZ is about half the large price); size from the load test, not from this model.
- VPC endpoints for S3 and Secrets Manager reduce NAT data processing; the S3 gateway endpoint is free and also serves ECR image layers. ECR interface endpoints (about 44 per stack) cost more than the NAT charge they save at this scale. One NAT gateway in staging.
- A tenant with low traffic can sit on the shared stack instead of a dedicated one; keep dedicated for contractual 99.95 percent or isolation.

## What this model leaves out

- Support plan, taxes, and the third-party tools (PagerDuty, Slack, GitHub).
- Data transfer between zones beyond a small allowance, and cross-region traffic (none for EU tenants).
- The second cloud in the change request; add it once its provider layer is sized.
- Real traffic: replace the assumptions (100 req/s per pod, 4 jobs per worker) with load-test results and re-run the totals.
