# Outputs of the previous stages.
data "terraform_remote_state" "stage" {
  for_each = {
    ec2       = "01-ec2"
    data      = "02-persistencia"
    cache     = "03-cache"
    events    = "04-notificaciones"
    reminders = "05-recordatorios"
  }

  backend = "local"

  config = {
    path = "${path.module}/../../${each.value}/terraform/terraform.tfstate"
  }
}

locals {
  network   = data.terraform_remote_state.stage["ec2"].outputs
  data      = data.terraform_remote_state.stage["data"].outputs
  cache     = data.terraform_remote_state.stage["cache"].outputs
  events    = data.terraform_remote_state.stage["events"].outputs
  reminders = data.terraform_remote_state.stage["reminders"].outputs

  # Everything the app needs to know, none of it secret. ECS reuses this map in stage 07.
  app_environment = {
    AWS_DEFAULT_REGION = var.region
    DB_HOST            = local.data.db_host
    DB_NAME            = "tickets"
    DB_SECRET_ARN      = local.data.db_secret_arn
    PGSSLMODE          = "require"
    S3_BUCKET          = local.data.bucket
    REDIS_URL          = local.cache.redis_url
    QUEUE_URL          = local.events.queue_url
    QUEUE_ARN          = local.events.queue_arn
    NOTIFY_EMAIL       = local.events.notify_email
    TICKET_DUE_MINUTES = tostring(local.events.ticket_due_minutes)
    SCHEDULE_GROUP     = local.reminders.schedule_group
    SCHEDULER_ROLE_ARN = local.reminders.scheduler_role_arn
  }

  # The .env file of each instance. No profiles: nothing runs locally besides web and app.
  env_file = join("\n", concat(
    ["COMPOSE_PROFILES=", "BIND_ADDRESS=0.0.0.0", "APP_PORT=8080", "POSTGRES_DB=tickets", "RABBITMQ_URL="],
    [for name, value in local.app_environment : "${name}=${value}" if name != "DB_NAME"],
  ))
}

# --- Shared configuration ---
# Every replica must sign sessions with the same key, or a login made on one fails on the other.
# Ephemeral and write-only (_wo) values never reach the state or the plan.

ephemeral "random_password" "jwt" {
  length  = 64
  special = false
}

resource "aws_secretsmanager_secret" "jwt" {
  name_prefix             = "${var.name}-jwt-"
  recovery_window_in_days = 0 # Lab only: delete immediately.
}

resource "aws_secretsmanager_secret_version" "jwt" {
  secret_id                = aws_secretsmanager_secret.jwt.id
  secret_string_wo         = ephemeral.random_password.jwt.result
  secret_string_wo_version = 1
}

# Read back what was stored, so the instances and (later) the ECS tasks share one key.
ephemeral "aws_secretsmanager_secret_version" "jwt" {
  secret_id = aws_secretsmanager_secret_version.jwt.secret_id
}

resource "aws_secretsmanager_secret" "env" {
  name_prefix             = "${var.name}-env-"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "env" {
  secret_id        = aws_secretsmanager_secret.env.id
  secret_string_wo = "${local.env_file}\nJWT_SECRET=${ephemeral.aws_secretsmanager_secret_version.jwt.secret_string}\n"
  # A new number makes Terraform write the secret again: it changes whenever the configuration does.
  secret_string_wo_version = parseint(substr(sha256(local.env_file), 0, 7), 16)
}

resource "aws_iam_role_policy" "read_env" {
  name = "read-env"
  role = local.network.app_role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = aws_secretsmanager_secret.env.arn
    }]
  })
}
