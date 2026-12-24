resource "aws_ecr_repository" "image" {
  for_each = toset(["api", "web"])

  name         = "${var.name}-${each.key}"
  force_delete = true # Lab only: destroy also deletes the images.
}

resource "aws_ecs_cluster" "main" {
  name = var.name
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.name}"
  retention_in_days = 7
}

# --- Two roles ---

data "aws_iam_policy_document" "ecs_tasks" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# Execution role: ECS uses it before our code runs, to pull the images, write logs and inject JWT_SECRET.
resource "aws_iam_role" "execution" {
  name               = "${var.name}-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks.json
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "execution_secret" {
  name = "read-jwt-secret"
  role = aws_iam_role.execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = local.lb.jwt_secret_arn
    }]
  })
}

# Task role: our code uses it. The same three policies the EC2 role had.
resource "aws_iam_role" "task" {
  name               = "${var.name}-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks.json
}

resource "aws_iam_role_policy_attachment" "task" {
  for_each = {
    data      = local.data.app_policy_arn
    events    = local.events.events_policy_arn
    reminders = local.reminders.reminders_policy_arn
  }

  role       = aws_iam_role.task.name
  policy_arn = each.value
}

# --- Task and service ---

locals {
  logs = {
    logDriver = "awslogs"
    options = {
      awslogs-group         = aws_cloudwatch_log_group.app.name
      awslogs-region        = var.region
      awslogs-stream-prefix = "task"
    }
  }

  app_container = {
    name         = "app"
    image        = "${aws_ecr_repository.image["api"].repository_url}:${var.image_tag}"
    essential    = true
    portMappings = [{ containerPort = 8000 }]

    environment = [
      for name, value in merge(local.lb.app_environment, var.extra_environment) : { name = name, value = value }
    ]
    secrets = [{ name = "JWT_SECRET", valueFrom = local.lb.jwt_secret_arn }]

    logConfiguration = local.logs
  }

  # Containers of one task share localhost, like processes on one machine.
  web_container = {
    name             = "web"
    image            = "${aws_ecr_repository.image["web"].repository_url}:${var.image_tag}"
    essential        = true
    portMappings     = [{ containerPort = 8080 }]
    environment      = [{ name = "API_HOST", value = "localhost" }]
    dependsOn        = [{ containerName = "app", condition = "START" }]
    logConfiguration = local.logs
  }
}

resource "aws_ecs_task_definition" "app" {
  family                   = var.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode(concat([local.app_container], var.serve_frontend ? [local.web_container] : []))
}

resource "aws_security_group" "task" {
  name        = "${var.name}-task"
  description = "IT Tickets containers"
  vpc_id      = local.network.vpc_id
  tags        = { Name = "${var.name}-task" }
}

resource "aws_vpc_security_group_ingress_rule" "task_from_alb" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = local.lb.alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = local.entry.port
  to_port                      = local.entry.port
}

resource "aws_vpc_security_group_egress_rule" "alb_to_task" {
  security_group_id            = local.lb.alb_security_group_id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = local.entry.port
  to_port                      = local.entry.port
}

resource "aws_vpc_security_group_egress_rule" "task" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "db_from_task" {
  security_group_id            = local.data.db_security_group_id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "cache_from_task" {
  security_group_id            = local.cache.cache_security_group_id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

# Fargate tasks have their own IP address, so the target group lists IPs, not instances.
resource "aws_lb_target_group" "tasks" {
  name                 = "${var.name}-ecs"
  vpc_id               = local.network.vpc_id
  target_type          = "ip"
  protocol             = "HTTP"
  port                 = 8080
  deregistration_delay = 30

  health_check {
    path    = "/api/health"
    matcher = "200"
  }
}

# The cut-over: this rule sends every request to the tasks, ahead of the listener's default (the EC2 instances).
# Deleting the rule is the rollback.
resource "aws_lb_listener_rule" "tasks" {
  listener_arn = local.lb.listener_arn
  priority     = 10

  condition {
    path_pattern {
      values = ["/*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tasks.arn
  }
}

resource "aws_ecs_service" "app" {
  name            = var.name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = var.tasks
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 60

  # Public subnets give the task a way out to AWS without sending its traffic through the NAT gateway.
  # Its security group only accepts traffic from the load balancer.
  network_configuration {
    subnets          = local.network.public_subnet_ids
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.tasks.arn
    container_name   = local.entry.container
    container_port   = local.entry.port
  }

  depends_on = [aws_lb_listener_rule.tasks, aws_iam_role_policy_attachment.execution, aws_iam_role_policy_attachment.task]
}
