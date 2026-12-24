# Outputs of the previous stages.
data "terraform_remote_state" "ec2" {
  backend = "local"

  config = {
    path = "${path.module}/../../01-ec2/terraform/terraform.tfstate"
  }
}

data "terraform_remote_state" "data" {
  backend = "local"

  config = {
    path = "${path.module}/../../02-persistencia/terraform/terraform.tfstate"
  }
}

data "terraform_remote_state" "events" {
  backend = "local"

  config = {
    path = "${path.module}/../../04-notificaciones/terraform/terraform.tfstate"
  }
}

data "aws_caller_identity" "current" {}

locals {
  network = data.terraform_remote_state.ec2.outputs
  data    = data.terraform_remote_state.data.outputs
  events  = data.terraform_remote_state.events.outputs
}

# --- Reminders ---
# The app creates one schedule per ticket. Terraform only manages the group and the role.

resource "aws_scheduler_schedule_group" "tickets" {
  name = var.name
}

data "aws_iam_policy_document" "scheduler_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [aws_scheduler_schedule_group.tickets.arn]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${var.name}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_trust.json
}

resource "aws_iam_role_policy" "scheduler" {
  name = "send"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = local.events.queue_arn
    }]
  })
}

# --- Permissions for the app ---

data "aws_iam_policy_document" "reminders" {
  statement {
    sid       = "ManageReminders"
    actions   = ["scheduler:CreateSchedule", "scheduler:DeleteSchedule"]
    resources = ["arn:aws:scheduler:${var.region}:${data.aws_caller_identity.current.account_id}:schedule/${var.name}/ticket-*"]
  }

  # Handing a role to a service needs its own permission.
  statement {
    sid       = "PassSchedulerRole"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.scheduler.arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["scheduler.amazonaws.com"]
    }
  }
}

# A standalone policy, so later roles (the ECS task, the ingest worker) can reuse it.
resource "aws_iam_policy" "reminders" {
  name   = "${var.name}-reminders"
  policy = data.aws_iam_policy_document.reminders.json
}

resource "aws_iam_role_policy_attachment" "ec2" {
  role       = local.network.app_role_name
  policy_arn = aws_iam_policy.reminders.arn
}

# --- The worker reaches the database ---
# Lambda runs outside our VPC. To read RDS it gets network interfaces in the private subnets.

resource "aws_security_group" "worker" {
  name        = "${var.name}-worker"
  description = "IT Tickets Lambda functions"
  vpc_id      = local.network.vpc_id
  tags        = { Name = "${var.name}-worker" }
}

resource "aws_vpc_security_group_egress_rule" "worker" {
  security_group_id = aws_security_group.worker.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "db_from_worker" {
  security_group_id            = local.data.db_security_group_id
  description                  = "PostgreSQL from the Lambda functions"
  referenced_security_group_id = aws_security_group.worker.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# --- A way out for the private subnets ---
# A function inside the VPC has no public IP. It still has to call SES and Secrets Manager,
# which live outside the VPC, so the private subnets get a route through a NAT gateway.
# The NAT gateway is billed by the hour: it is the most expensive resource of this stage.

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.name}-nat" }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = local.network.public_subnet_ids[0]
  tags          = { Name = var.name }
}

resource "aws_route_table" "private" {
  vpc_id = local.network.vpc_id
  tags   = { Name = "${var.name}-private" }

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = local.network.private_subnet_ids[count.index]
  route_table_id = aws_route_table.private.id
}
