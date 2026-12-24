output "env" {
  description = "Líneas para agregar al .env de la instancia."
  value       = <<-EOT
    SCHEDULE_GROUP=${aws_scheduler_schedule_group.tickets.name}
    SCHEDULER_ROLE_ARN=${aws_iam_role.scheduler.arn}
  EOT
}

output "stage04_tfvars" {
  description = "Configuración para la capa de la etapa 04: conecta el worker con la base de datos."
  value = {
    worker_database = {
      subnet_ids        = local.network.private_subnet_ids
      security_group_id = aws_security_group.worker.id
      db_host           = local.data.db_host
      db_secret_arn     = local.data.db_secret_arn
    }
  }

  depends_on = [aws_route_table_association.private, aws_vpc_security_group_ingress_rule.db_from_worker]
}

# Read by the next stages.
output "schedule_group" {
  value = aws_scheduler_schedule_group.tickets.name
}

output "scheduler_role_arn" {
  value = aws_iam_role.scheduler.arn
}

output "reminders_policy_arn" {
  value = aws_iam_policy.reminders.arn
}

output "worker_security_group_id" {
  value = aws_security_group.worker.id
}
