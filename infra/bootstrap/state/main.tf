# One-off bootstrap: remote-state bucket for every other stack. Run once with local state.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

variable "region" {
  type    = string
  default = "eu-west-1"
}

variable "bucket_name" {
  type        = string
  description = "Globally unique state bucket name."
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
  description = "Extra tags (cost_center, owner, environment) for every resource of the bootstrap stack."
}

provider "aws" {
  region = var.region

  default_tags {
    tags = merge(var.tags, {
      project    = var.project
      stack      = "bootstrap"
      managed_by = "opentofu"
    })
  }
}

resource "aws_s3_bucket" "state" {
  bucket = var.bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "bucket" {
  value = aws_s3_bucket.state.id
}
