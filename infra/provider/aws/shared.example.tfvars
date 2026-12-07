# Example values for the shared stack. Every variable of infra/provider/aws is listed; defaults are shown where you do not need to change them.
# scripts/tenant-tfvars.sh generates the same file from tenants/<name>.yaml for CI; use this one for a manual run:
#   terraform apply -var-file=shared.example.tfvars

# Identity and placement
name              = "shared"
region            = "eu-west-1"
data_residency    = "eu"               # eu, us or global; an EU stack must be in an EU region
api_allowed_cidrs = ["203.0.113.0/24"] # replace with your egress IP range

# Network and cluster
vpc_cidr           = "10.0.0.0/16"
kubernetes_version = "1.33"
builtin_node_pools = ["general-purpose", "system"]

# Postgres (RDS)
db_instance_class              = "db.m6g.large"
db_multi_az                    = true
db_backup_retention_days       = 7
db_connections_alarm_threshold = 700 # about 80% of max_connections for the instance class

# Redis (ElastiCache); turn TLS on only after confirming the app speaks TLS to Redis
redis_node_type          = "cache.m6g.large"
redis_transit_encryption = false

# Alarms: each address must confirm the subscription email
alarm_emails = ["oncall@example.com"] # replace

# Images: must match infra/bootstrap/state
ecr_repository_name = "devops-assignment/app"

# Public hostname (optional): set both to get an ACM certificate; set alb_dns_name in a second apply for the alias record
domain_name    = null # for example "api.example.com"
hosted_zone_id = null # for example "Z0123456789ABCDEFGHIJ"
alb_dns_name   = null # the address shown on the Ingress once the app is deployed

# Tags on every resource
project = "devops-assignment"
tags = {
  cost_center = "REPLACE-ME" # replace with your cost center code
  owner       = "REPLACE-ME" # team or person accountable for the stack
  environment = "production"
}

# Managed Argo CD (optional; needs IAM Identity Center in the account)
enable_argocd_capability = false
idc_instance_arn         = null
idc_region               = null
argocd_admin_group_id    = null
