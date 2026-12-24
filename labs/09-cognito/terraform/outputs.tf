output "user_pool_id" {
  value = aws_cognito_user_pool.main.id
}

output "stage07_tfvars" {
  description = "Configuración para la capa de la etapa 07: la aplicación deja el login local y valida tokens de Cognito."
  value = {
    extra_environment = {
      COGNITO_ISSUER    = "https://${aws_cognito_user_pool.main.endpoint}"
      COGNITO_CLIENT_ID = aws_cognito_user_pool_client.app.id
      COGNITO_DOMAIN    = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${var.region}.amazoncognito.com"
    }
  }
}
