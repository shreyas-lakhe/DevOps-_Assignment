resource "terraform_data" "argocd_guard" {
  count = var.enable_argocd_capability ? 1 : 0

  lifecycle {
    precondition {
      condition     = var.idc_instance_arn != null && var.argocd_admin_group_id != null
      error_message = "enable_argocd_capability requires idc_instance_arn and argocd_admin_group_id."
    }
  }
}

module "argocd_capability" {
  source  = "terraform-aws-modules/eks/aws//modules/capability"
  version = "~> 21.0"

  create = var.enable_argocd_capability

  name         = "${var.name}-argocd"
  cluster_name = module.eks.cluster_name
  type         = "ARGOCD"

  configuration = {
    argo_cd = {
      aws_idc = {
        idc_instance_arn = var.idc_instance_arn
        idc_region       = var.idc_region
      }
      namespace = "argocd"
      rbac_role_mapping = [{
        role     = "ADMIN"
        identity = [{ id = var.argocd_admin_group_id, type = "SSO_GROUP" }]
      }]
    }
  }

  depends_on = [terraform_data.argocd_guard]
}
