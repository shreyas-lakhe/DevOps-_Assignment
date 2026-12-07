variable "name" {
  type        = string
  description = "Stack name, e.g. shared or tenant-acme."
}

variable "region" {
  type    = string
  default = "eu-west-1"
}

variable "data_residency" {
  type        = string
  description = "Residency class of the data in this stack."
  validation {
    condition     = contains(["eu", "us", "global"], var.data_residency)
    error_message = "data_residency must be eu, us or global."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "kubernetes_version" {
  type    = string
  default = "1.33"
}

variable "api_allowed_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to reach the public EKS API endpoint."
}

# Auto Mode built-in pools host platform components; app pools are in templates/.
variable "builtin_node_pools" {
  type    = list(string)
  default = ["general-purpose", "system"]
}

variable "db_instance_class" {
  type    = string
  default = "db.m6g.large"
}

variable "db_multi_az" {
  type    = bool
  default = true
}

variable "db_backup_retention_days" {
  type    = number
  default = 7
}

variable "redis_node_type" {
  type    = string
  default = "cache.m6g.large"
}

# The app is a black box; flip to true only after confirming it speaks TLS to Redis.
variable "redis_transit_encryption" {
  type    = bool
  default = false
}

variable "domain_name" {
  type        = string
  default     = null
  description = "Public hostname for the API, e.g. api.acme.example.com. Enables the ACM certificate."
}

variable "hosted_zone_id" {
  type        = string
  default     = null
  description = "Route 53 public hosted zone that contains domain_name."
}

variable "alb_dns_name" {
  type        = string
  default     = null
  description = "DNS name of the ALB created by the Ingress. Set after the first apply to create the alias record."
}

variable "project" {
  type        = string
  default     = "devops-assignment"
  description = "Value of the project tag on every resource."
}

variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Tags for this stack, set under infra.tags in the tenant file. cost_center, owner and environment are required; others are allowed."

  validation {
    condition     = alltrue([for k in ["cost_center", "owner", "environment"] : try(length(var.tags[k]) > 0, false)])
    error_message = "tags must include non-empty cost_center, owner and environment."
  }
}

# Managed Argo CD (EKS capability). Needs IAM Identity Center in the account.
variable "enable_argocd_capability" {
  type    = bool
  default = false
}

variable "idc_instance_arn" {
  type    = string
  default = null
}

variable "idc_region" {
  type    = string
  default = null
}

variable "argocd_admin_group_id" {
  type        = string
  default     = null
  description = "Identity Center group ID mapped to Argo CD ADMIN."
}
