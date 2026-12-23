# Outputs of the previous sessions.
data "terraform_remote_state" "ec2" {
  backend = "local"

  config = {
    path = "${path.module}/../../01-ec2/terraform/terraform.tfstate"
  }
}

data "terraform_remote_state" "data" {
  backend = "local"

  config = {
    path = "${path.module}/../../02-managed-services/terraform/terraform.tfstate"
  }
}

data "aws_caller_identity" "current" {}

locals {
  network = data.terraform_remote_state.ec2.outputs
  data    = data.terraform_remote_state.data.outputs
  app_url = "https://${aws_cloudfront_distribution.app.domain_name}"
}
