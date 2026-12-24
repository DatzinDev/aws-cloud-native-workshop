output "repository_urls" {
  description = "Repositorios de ECR: api y web."
  value       = { for name, repository in aws_ecr_repository.image : name => repository.repository_url }
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "service_name" {
  value = aws_ecs_service.app.name
}
