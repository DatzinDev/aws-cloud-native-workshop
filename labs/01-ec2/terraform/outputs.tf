output "ssh" {
  description = "Conexión a la instancia."
  value       = "ssh -i ~/.ssh/it-tickets ec2-user@${aws_instance.app.public_ip}"
}

output "tunnel" {
  description = "Túnel a la aplicación; después abre http://localhost:8080."
  value       = "ssh -i ~/.ssh/it-tickets -N -L 8080:localhost:8080 ec2-user@${aws_instance.app.public_ip}"
}

# Read by the next sessions.
output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "app_security_group_id" {
  value = aws_security_group.app.id
}

output "app_role_name" {
  value = aws_iam_role.app.name
}
