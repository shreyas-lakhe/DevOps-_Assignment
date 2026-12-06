# Non-secret connection details for External Secrets / Helm values.
resource "aws_secretsmanager_secret" "app_config" {
  name_prefix = "${var.name}/app-config-"
}

resource "aws_secretsmanager_secret_version" "app_config" {
  secret_id = aws_secretsmanager_secret.app_config.id
  secret_string = jsonencode({
    DB_HOST   = aws_db_instance.postgres.address
    DB_PORT   = "5432"
    DB_NAME   = "app"
    REDIS_URL = "redis${var.redis_transit_encryption ? "s" : ""}://${aws_elasticache_replication_group.redis.primary_endpoint_address}:6379"
  })
}

# Pod Identity lets External Secrets read only this stack's secrets.
data "aws_iam_policy_document" "pods_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "external_secrets" {
  statement {
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = [aws_secretsmanager_secret.app_config.arn, aws_db_instance.postgres.master_user_secret[0].secret_arn]
  }
}

resource "aws_iam_role" "external_secrets" {
  name_prefix        = "${var.name}-eso-"
  assume_role_policy = data.aws_iam_policy_document.pods_assume.json
}

resource "aws_iam_role_policy" "external_secrets" {
  role   = aws_iam_role.external_secrets.id
  policy = data.aws_iam_policy_document.external_secrets.json
}

resource "aws_eks_pod_identity_association" "external_secrets" {
  cluster_name    = module.eks.cluster_name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = aws_iam_role.external_secrets.arn
}
