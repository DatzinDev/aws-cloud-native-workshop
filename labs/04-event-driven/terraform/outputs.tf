output "queue_url" {
  value = aws_sqs_queue.notifications.url
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.url
}

output "worker_name" {
  value = aws_lambda_function.worker.function_name
}

output "session3_tfvars" {
  description = "Configuración para la capa de la sesión 3."
  value = {
    extra_environment = {
      QUEUE_URL          = aws_sqs_queue.notifications.url
      QUEUE_ARN          = aws_sqs_queue.notifications.arn
      SCHEDULE_GROUP     = aws_scheduler_schedule_group.tickets.name
      SCHEDULER_ROLE_ARN = aws_iam_role.scheduler.arn
      NOTIFY_EMAIL       = var.notify_email
      TICKET_DUE_MINUTES = tostring(var.ticket_due_minutes)
    }
  }
}
