terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.59, < 7.0"
    }
  }

  # Remote state: create the bucket once, then uncomment and run `terraform init -migrate-state`.
  # S3 native locking (use_lockfile) replaces the old DynamoDB lock table.
  # backend "s3" {
  #   bucket       = "<your-tfstate-bucket>"
  #   key          = "platform-lab/aws/eks/terraform.tfstate"
  #   region       = "eu-west-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags
  }
}
