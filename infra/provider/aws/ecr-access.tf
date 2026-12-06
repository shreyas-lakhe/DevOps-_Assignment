variable "ecr_repository_name" {
  type        = string
  default     = "devops-assignment/app"
  description = "Must match the repository created in infra/bootstrap/state."
}

data "aws_caller_identity" "current" {}

# Kyverno verifies image signatures stored next to the image in ECR, so it needs read access.
data "aws_iam_policy_document" "kyverno_ecr" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability", "ecr:DescribeImages"]
    resources = ["arn:aws:ecr:${var.region}:${data.aws_caller_identity.current.account_id}:repository/${var.ecr_repository_name}"]
  }
}

resource "aws_iam_role" "kyverno_ecr" {
  name_prefix        = "${var.name}-kyverno-"
  assume_role_policy = data.aws_iam_policy_document.pods_assume.json
}

resource "aws_iam_role_policy" "kyverno_ecr" {
  role   = aws_iam_role.kyverno_ecr.id
  policy = data.aws_iam_policy_document.kyverno_ecr.json
}

# ASSUMPTION: service account name used by the Kyverno chart's admission controller.
resource "aws_eks_pod_identity_association" "kyverno_ecr" {
  cluster_name    = module.eks.cluster_name
  namespace       = "kyverno"
  service_account = "kyverno-admission-controller"
  role_arn        = aws_iam_role.kyverno_ecr.arn
}
