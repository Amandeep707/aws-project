terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0, < 7.0"
    }
  }

  # Same bucket as bootstrap, DIFFERENT key -> separate state file per environment.
  backend "s3" {
    bucket       = "aman-aws-platform-tfstate-065241263605"
    key          = "environments/dev/terraform.tfstate"
    region       = "ap-southeast-2"
    profile      = "aws-project"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region  = "ap-southeast-2"
  profile = "aws-project"

  default_tags {
    tags = {
      Project     = "Enterprise-AWS-Platform"
      ManagedBy   = "Terraform"
      Environment = "dev"
    }
  }
}
