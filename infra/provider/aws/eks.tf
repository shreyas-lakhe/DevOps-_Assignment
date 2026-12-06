module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.api_allowed_cidrs

  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  enabled_log_types = ["api", "audit", "authenticator"]

  # EKS Auto Mode: AWS runs compute, load balancing and block storage.
  compute_config = {
    enabled    = true
    node_pools = var.builtin_node_pools
  }
  create_auto_mode_iam_resources = true

  # Auto Mode nodes use the cluster primary security group.
  create_node_security_group = false
}
