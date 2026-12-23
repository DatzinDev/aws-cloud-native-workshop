output "app_url" {
  description = "Dirección de la aplicación."
  value       = local.app_url
}

output "repository_url" {
  description = "Repositorio de ECR."
  value       = aws_ecr_repository.app.repository_url
}

output "user_pool_id" {
  value = aws_cognito_user_pool.main.id
}

# Read by session 4.
output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "task_role_name" {
  value = aws_iam_role.task.name
}
