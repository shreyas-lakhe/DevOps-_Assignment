terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 6.59, < 7.0" }
  }

  # Partial config; supply with: init -backend-config=backend.hcl (see backend.example.hcl).
  backend "s3" {}
}

locals {
  # Applied to every taggable resource by the provider, and to Auto Mode nodes and ALBs through the manifests.
  resource_tags = merge(var.tags, {
    project        = var.project
    stack          = var.name
    data_residency = var.data_residency
    managed_by     = "opentofu"
  })
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.resource_tags
  }
}
