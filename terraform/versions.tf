terraform {
  required_version = ">= 1.6.0"

  # Estado remoto en S3. El bucket se crea una sola vez (ver README, sección 9).
  # Bucket, key y región se pasan con -backend-config desde el workflow o localmente.
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Empaqueta el código del Lambda authorizer (authorizer.tf)
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.region
}
