output "env" {
  description = "Líneas para agregar al .env de la instancia."
  value       = <<-EOT
    DB_HOST=${aws_db_instance.main.address}
    DB_SECRET_ARN=${aws_secretsmanager_secret.db.arn}
    PGSSLMODE=require
    S3_BUCKET=${aws_s3_bucket.attachments.bucket}
  EOT
}

# Read by the next stages.
output "db_host" {
  value = aws_db_instance.main.address
}

output "db_secret_arn" {
  value = aws_secretsmanager_secret.db.arn
}

output "db_security_group_id" {
  value = aws_security_group.db.id
}

output "bucket" {
  value = aws_s3_bucket.attachments.bucket
}

output "app_policy_arn" {
  value = aws_iam_policy.app.arn
}
