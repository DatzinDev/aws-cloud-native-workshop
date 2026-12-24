output "alerts_url" {
  description = "Dirección a la que el sistema externo envía sus alertas."
  value       = "${aws_apigatewayv2_api.ingest.api_endpoint}/integrations/alerts"
}

output "client_role_arn" {
  description = "Rol que asume el sistema externo."
  value       = aws_iam_role.client.arn
}

output "queue_url" {
  value = aws_sqs_queue.ingest.url
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.url
}
