data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# The recipe for a server. Same role and key pair as the instance of stage 01.
resource "aws_launch_template" "app" {
  name          = var.name
  image_id      = data.aws_ssm_parameter.al2023.insecure_value
  instance_type = var.instance_type
  key_name      = local.network.key_name

  iam_instance_profile {
    name = local.network.instance_profile_name
  }

  network_interfaces {
    associate_public_ip_address = true # No NAT gateway in the public subnets: the instance needs a way out.
    security_groups             = [local.network.app_security_group_id]
  }

  # Two hops let the containers reach the role credentials.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # A fixed ref: every replica runs the same code, today and when one is replaced next week.
  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -euxo pipefail
    dnf install -y git
    git clone ${var.repo_url} /opt/app
    cd /opt/app
    git checkout ${var.repo_ref}
    ./labs/06-escalamiento/arrancar.sh ${aws_secretsmanager_secret.env.arn}
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-asg" }
  }
}

resource "aws_autoscaling_group" "app" {
  name                = var.name
  min_size            = 0
  desired_capacity    = var.instances
  max_size            = 3 # A hard ceiling on what this lab can cost.
  vpc_zone_identifier = local.network.public_subnet_ids
  target_group_arns   = [aws_lb_target_group.instances.arn]

  # Replace an instance when the load balancer says it is unhealthy, not only when EC2 does.
  health_check_type         = "ELB"
  health_check_grace_period = 600 # A new instance installs Docker and builds the images first.

  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }

  depends_on = [aws_secretsmanager_secret_version.env, aws_iam_role_policy.read_env]
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "cpu"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    target_value = 60

    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
  }
}
