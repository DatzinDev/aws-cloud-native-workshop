# Adopts the bucket you created in the console. It does not create a new one.
terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

variable "bucket_name" {
  description = "Nombre del bucket creado en la consola."
  type        = string
}

import {
  to = aws_s3_bucket.attachments
  id = var.bucket_name
}

resource "aws_s3_bucket" "attachments" {
  bucket = var.bucket_name

  # The bucket holds the workshop's files: Terraform must refuse to delete it.
  lifecycle {
    prevent_destroy = true
  }
}
