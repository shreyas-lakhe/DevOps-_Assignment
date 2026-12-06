variable "github_repository" {
  type        = string
  default     = ""
  description = "owner/repo allowed to assume the CI roles. Empty skips the CI roles."
}

locals {
  ci_enabled = var.github_repository != ""
  oidc_host  = "token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  count = local.ci_enabled ? 1 : 0

  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "plan_trust" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values = [
        "repo:${var.github_repository}:pull_request",
        "repo:${var.github_repository}:ref:refs/heads/main",
      ]
    }
  }
}

data "aws_iam_policy_document" "apply_trust" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Only jobs that passed the GitHub environment approval can apply.
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${var.github_repository}:environment:infra-apply"]
    }
  }
}

data "aws_iam_policy_document" "state_access" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }
}

resource "aws_iam_role" "plan" {
  count              = local.ci_enabled ? 1 : 0
  name               = "ci-terraform-plan"
  assume_role_policy = data.aws_iam_policy_document.plan_trust[0].json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  count      = local.ci_enabled ? 1 : 0
  role       = aws_iam_role.plan[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "plan_state" {
  count  = local.ci_enabled ? 1 : 0
  role   = aws_iam_role.plan[0].id
  policy = data.aws_iam_policy_document.state_access[0].json
}

resource "aws_iam_role" "apply" {
  count              = local.ci_enabled ? 1 : 0
  name               = "ci-terraform-apply"
  assume_role_policy = data.aws_iam_policy_document.apply_trust[0].json
}

# Broad on purpose for the assignment; scope down before real use (listed as a risk).
resource "aws_iam_role_policy_attachment" "apply_admin" {
  count      = local.ci_enabled ? 1 : 0
  role       = aws_iam_role.apply[0].name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

output "ci_plan_role_arn" {
  value = try(aws_iam_role.plan[0].arn, null)
}

output "ci_apply_role_arn" {
  value = try(aws_iam_role.apply[0].arn, null)
}

# ECR access for CI. Push is trusted only from main; read is for promotion jobs that verify signatures.
data "aws_iam_policy_document" "ecr_push_trust" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${var.github_repository}:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "ecr_read_trust" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = [for e in ["staging", "ring0", "ring1", "ring2"] : "repo:${var.github_repository}:environment:${e}"]
    }
  }
}

data "aws_iam_policy_document" "ecr_push" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer", "ecr:DescribeImages",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
}

data "aws_iam_policy_document" "ecr_read" {
  count = local.ci_enabled ? 1 : 0

  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability", "ecr:DescribeImages"]
    resources = [aws_ecr_repository.app.arn]
  }
}

resource "aws_iam_role" "ecr_push" {
  count              = local.ci_enabled ? 1 : 0
  name               = "ci-ecr-push"
  assume_role_policy = data.aws_iam_policy_document.ecr_push_trust[0].json
}

resource "aws_iam_role_policy" "ecr_push" {
  count  = local.ci_enabled ? 1 : 0
  role   = aws_iam_role.ecr_push[0].id
  policy = data.aws_iam_policy_document.ecr_push[0].json
}

resource "aws_iam_role" "ecr_read" {
  count              = local.ci_enabled ? 1 : 0
  name               = "ci-ecr-read"
  assume_role_policy = data.aws_iam_policy_document.ecr_read_trust[0].json
}

resource "aws_iam_role_policy" "ecr_read" {
  count  = local.ci_enabled ? 1 : 0
  role   = aws_iam_role.ecr_read[0].id
  policy = data.aws_iam_policy_document.ecr_read[0].json
}

output "ci_ecr_push_role_arn" {
  value = try(aws_iam_role.ecr_push[0].arn, null)
}

output "ci_ecr_read_role_arn" {
  value = try(aws_iam_role.ecr_read[0].arn, null)
}
