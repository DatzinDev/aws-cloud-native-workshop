output "app_url" {
  description = "Dirección de la aplicación. Solo responde a tu IP."
  value       = "http://${aws_lb.app.dns_name}"
}

output "asg_name" {
  value = aws_autoscaling_group.app.name
}

# Read by the next stages.
output "alb_dns_name" {
  value = aws_lb.app.dns_name
}

output "alb_security_group_id" {
  value = aws_security_group.alb.id
}

output "listener_arn" {
  value = aws_lb_listener.http.arn
}

output "app_environment" {
  value = local.app_environment
}

output "jwt_secret_arn" {
  value = aws_secretsmanager_secret.jwt.arn
}
