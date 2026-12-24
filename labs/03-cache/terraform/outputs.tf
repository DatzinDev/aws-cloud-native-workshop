output "env" {
  description = "Línea para agregar al .env de la instancia."
  value       = "REDIS_URL=${local.redis_url}\n"
}

# Read by the next stages.
output "redis_url" {
  value = local.redis_url
}

output "cache_security_group_id" {
  value = aws_security_group.cache.id
}
