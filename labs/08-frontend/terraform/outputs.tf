output "app_url" {
  description = "Dirección de la aplicación, con HTTPS."
  value       = "https://${aws_cloudfront_distribution.app.domain_name}"
}

output "frontend_bucket" {
  value = aws_s3_bucket.frontend.bucket
}

output "distribution_id" {
  value = aws_cloudfront_distribution.app.id
}
