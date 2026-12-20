terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # State holds details of the whole setup, so a real project keeps it in S3
  # with a lock, not on a laptop:
  #   backend "s3" { bucket = "...", key = "payments.tfstate", use_lockfile = true }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { project = var.name, managed_by = "terraform" }
  }
}
