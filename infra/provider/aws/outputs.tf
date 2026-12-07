# Provider-layer contract: the platform and app layers consume only these values.
output "cluster_name" {
  value = module.eks.cluster_name
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region}"
}

output "db_host" {
  value = aws_db_instance.postgres.address
}

output "db_master_secret_arn" {
  value = aws_db_instance.postgres.master_user_secret[0].secret_arn
}

output "redis_endpoint" {
  value = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "app_config_secret_arn" {
  value = aws_secretsmanager_secret.app_config.arn
}

# AWS-only: apply with `terraform output -raw auto_mode_manifests | kubectl apply -f -`.
output "auto_mode_manifests" {
  value = templatefile("${path.module}/templates/auto-mode-nodepools.yaml.tftpl", {
    node_role     = module.eks.node_iam_role_name
    cluster_sg_id = module.eks.cluster_primary_security_group_id
    tags          = local.resource_tags
  })
}

output "api_certificate_arn" {
  description = "Validated ACM certificate for the Ingress annotation; null without a domain."
  value       = local.dns_enabled ? aws_acm_certificate_validation.api[0].certificate_arn : null
}

output "argocd_server_url" {
  value = module.argocd_capability.argocd_server_url
}

# Registers this cluster in the managed Argo CD (needs the argocd namespace to exist first).
output "argocd_cluster_secret" {
  value = templatefile("${path.module}/templates/argocd-cluster-secret.yaml.tftpl", {
    cluster_arn = module.eks.cluster_arn
  })
}
