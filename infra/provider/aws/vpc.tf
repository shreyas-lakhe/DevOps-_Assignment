data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)
}

# EU residency guard: fail the plan before anything is created outside the EU.
resource "terraform_data" "residency_guard" {
  lifecycle {
    precondition {
      condition     = var.data_residency != "eu" || startswith(var.region, "eu-")
      error_message = "data_residency=eu requires an eu-* region."
    }
    precondition {
      condition     = var.data_residency != "us" || startswith(var.region, "us-")
      error_message = "data_residency=us requires a us-* region."
    }
  }
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = var.name
  cidr = var.vpc_cidr
  azs  = local.azs

  private_subnets  = [for i in range(3) : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets   = [for i in range(3) : cidrsubnet(var.vpc_cidr, 8, 200 + i)]
  database_subnets = [for i in range(3) : cidrsubnet(var.vpc_cidr, 8, 210 + i)]

  create_database_subnet_group = true
  enable_nat_gateway           = true
  single_nat_gateway           = false
  one_nat_gateway_per_az       = true

  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }

  depends_on = [terraform_data.residency_guard]
}
