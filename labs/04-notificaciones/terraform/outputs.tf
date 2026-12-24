output "env" {
  description = "Líneas para agregar al .env de la instancia."
  value       = <<-EOT
    QUEUE_URL=${aws_sqs_queue.notifications.url}
    QUEUE_ARN=${aws_sqs_queue.notifications.arn}
    NOTIFY_EMAIL=${var.notify_email}
    TICKET_DUE_MINUTES=${var.ticket_due_minutes}
  EOT
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.url
}

output "worker_name" {
  value = aws_lambda_function.worker.function_name
}

# Read by the next stages.
output "queue_url" {
  value = aws_sqs_queue.notifications.url
}

output "queue_arn" {
  value = aws_sqs_queue.notifications.arn
}

output "events_policy_arn" {
  value = aws_iam_policy.events.arn
}

output "notify_email" {
  value = var.notify_email
}

output "ticket_due_minutes" {
  value = var.ticket_due_minutes
}
