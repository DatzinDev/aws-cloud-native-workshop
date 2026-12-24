data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "app" {
  name        = "${var.name}-app"
  description = "IT Tickets server"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.name}-app" }
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.app.id
  description       = "SSH from my IP"
  cidr_ipv4         = var.ssh_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# No permissions yet: stage 02 grants access to S3 and Secrets Manager.
resource "aws_iam_role" "app" {
  name = "${var.name}-ec2"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_instance_profile" "app" {
  name = aws_iam_role.app.name
  role = aws_iam_role.app.name
}

resource "aws_key_pair" "admin" {
  key_name   = var.name
  public_key = file(pathexpand(var.public_key_path))
}

resource "aws_instance" "app" {
  ami                         = data.aws_ssm_parameter.al2023.insecure_value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public[0].id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.app.name
  key_name                    = aws_key_pair.admin.key_name
  tags                        = { Name = var.name }

  # The same steps we ran by hand over SSH.
  user_data = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    dnf install -y git
    cd /home/ec2-user
    sudo -u ec2-user git clone ${var.repo_url} app
    cd app
    ./labs/01-ec2/instalar-docker.sh
    sudo -u ec2-user ./labs/01-ec2/crear-env.sh
    docker compose up --build -d
  EOF

  root_block_device {
    volume_type = "gp3"
    volume_size = 16
    encrypted   = true

    # The disk dies with the instance, and so do the database and the attachments on it.
    delete_on_termination = true
  }

  # Two hops let the containers reach the role credentials.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # A newer AMI must not replace a server that holds data.
  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_route_table_association.public]
}
