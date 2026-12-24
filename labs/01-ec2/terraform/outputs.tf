output "ssh" {
  description = "Conexión a la instancia."
  value       = "ssh -i ~/.ssh/it-tickets ec2-user@${aws_instance.app.public_ip}"
}

output "tunnel" {
  description = "Túnel a la aplicación (http://localhost:8080) y a los correos de prueba (http://localhost:8025)."
  value       = "ssh -i ~/.ssh/it-tickets -N -L 8080:localhost:8080 -L 8025:localhost:8025 ec2-user@${aws_instance.app.public_ip}"
}

# Read by the next stages.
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

output "instance_id" {
  value = aws_instance.app.id
}

output "instance_profile_name" {
  value = aws_iam_instance_profile.app.name
}

output "key_name" {
  value = aws_key_pair.admin.key_name
}
