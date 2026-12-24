# The app's address, created by stage 08.
data "terraform_remote_state" "frontend" {
  backend = "local"

  config = {
    path = "${path.module}/../../08-frontend/terraform/terraform.tfstate"
  }
}

data "aws_caller_identity" "current" {}

locals {
  app_url = data.terraform_remote_state.frontend.outputs.app_url
}

resource "aws_cognito_user_pool" "main" {
  name                     = var.name
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # Nobody can sign up on their own. The app links existing tickets by verified email.
  admin_create_user_config {
    allow_admin_create_user_only = true
  }
}

resource "aws_cognito_user_group" "roles" {
  for_each = toset(["User", "IT"])

  name         = each.key
  user_pool_id = aws_cognito_user_pool.main.id
}

# The account ID makes the login address unique.
resource "aws_cognito_user_pool_domain" "main" {
  domain                = "${var.name}-${data.aws_caller_identity.current.account_id}"
  user_pool_id          = aws_cognito_user_pool.main.id
  managed_login_version = 2
}

# Public client: a browser cannot keep a secret, so it uses PKCE.
resource "aws_cognito_user_pool_client" "app" {
  name            = var.name
  user_pool_id    = aws_cognito_user_pool.main.id
  generate_secret = false

  supported_identity_providers         = ["COGNITO"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email"]
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH"]
  callback_urls                        = ["${local.app_url}/"]
  logout_urls                          = ["${local.app_url}/"]
}

# Managed login shows no page until the client has a style.
resource "aws_cognito_managed_login_branding" "app" {
  user_pool_id                = aws_cognito_user_pool.main.id
  client_id                   = aws_cognito_user_pool_client.app.id
  use_cognito_provided_values = true
}
