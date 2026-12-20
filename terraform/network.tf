data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  zones = slice(data.aws_availability_zones.available.names, 0, 3)
}

# Three kinds of subnets. Only load balancers are public. Pods can reach the
# internet but not be reached from it. The database can do neither.
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.name
  cidr = "10.0.0.0/16"
  azs  = local.zones

  public_subnets   = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"]
  private_subnets  = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"] # every pod takes an address
  database_subnets = ["10.0.8.0/24", "10.0.9.0/24", "10.0.10.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = !var.production # one is cheaper, one per zone survives an outage

  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }
}
