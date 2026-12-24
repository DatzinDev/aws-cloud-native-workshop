# Outputs of the previous stages.
data "terraform_remote_state" "stage" {
  for_each = {
    ec2       = "01-ec2"
    data      = "02-persistencia"
    cache     = "03-cache"
    events    = "04-notificaciones"
    reminders = "05-recordatorios"
    lb        = "06-escalamiento"
  }

  backend = "local"

  config = {
    path = "${path.module}/../../${each.value}/terraform/terraform.tfstate"
  }
}

data "aws_caller_identity" "current" {}

locals {
  network   = data.terraform_remote_state.stage["ec2"].outputs
  data      = data.terraform_remote_state.stage["data"].outputs
  cache     = data.terraform_remote_state.stage["cache"].outputs
  events    = data.terraform_remote_state.stage["events"].outputs
  reminders = data.terraform_remote_state.stage["reminders"].outputs
  lb        = data.terraform_remote_state.stage["lb"].outputs
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# --- Its own queue ---
# A burst of alerts must not delay the emails of the tickets people create, so ingest does not share their queue.

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.name}-ingest-dlq"
  message_retention_seconds = 1209600 # 14 days, to have time to investigate.
}

resource "aws_sqs_queue" "ingest" {
  name                       = "${var.name}-ingest"
  visibility_timeout_seconds = 90 # Six times the worker's timeout.

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
}

# --- Entry function: validates and queues. No VPC, no database. ---

data "archive_file" "entry" {
  type        = "zip"
  source_file = "${path.module}/../lambda/entry.py"
  output_path = "${path.module}/entry.zip"
}

resource "aws_cloudwatch_log_group" "entry" {
  name              = "/aws/lambda/${var.name}-ingest-entry"
  retention_in_days = 7
}

resource "aws_iam_role" "entry" {
  name               = "${var.name}-ingest-entry"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy" "entry" {
  name = "entry"
  role = aws_iam_role.entry.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "QueueAlert"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.ingest.arn
      },
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.entry.arn}:*"
      },
    ]
  })
}

resource "aws_lambda_function" "entry" {
  function_name    = "${var.name}-ingest-entry"
  role             = aws_iam_role.entry.arn
  runtime          = "python3.13"
  handler          = "entry.handler"
  filename         = data.archive_file.entry.output_path
  source_code_hash = data.archive_file.entry.output_base64sha256
  timeout          = 5

  environment {
    variables = { INGEST_QUEUE_URL = aws_sqs_queue.ingest.url }
  }

  depends_on = [aws_cloudwatch_log_group.entry]
}

# --- Worker function: creates the ticket with the app's own rules ---

# Run ../../04-notificaciones/lambda/build.sh first: it fills this folder with the app, its libraries and the handler.
data "archive_file" "worker" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/build"
  output_path = "${path.module}/worker.zip"
  excludes    = ["__pycache__"]
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/aws/lambda/${var.name}-ingest-worker"
  retention_in_days = 7
}

resource "aws_iam_role" "worker" {
  name               = "${var.name}-ingest-worker"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy" "worker" {
  name = "worker"
  role = aws_iam_role.worker.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadQueue"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
        Resource = aws_sqs_queue.ingest.arn
      },
      {
        Sid      = "DatabaseSecret"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = local.data.db_secret_arn
      },
    ]
  })
}

# Network interfaces in the VPC, plus what the web app may do after saving a ticket: queue the email, schedule the reminder.
resource "aws_iam_role_policy_attachment" "worker" {
  for_each = {
    vpc       = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
    events    = local.events.events_policy_arn
    reminders = local.reminders.reminders_policy_arn
  }

  role       = aws_iam_role.worker.name
  policy_arn = each.value
}

# A new ticket invalidates the cached lists, so the function needs the cache too.
resource "aws_vpc_security_group_ingress_rule" "cache_from_worker" {
  security_group_id            = local.cache.cache_security_group_id
  description                  = "Redis from the Lambda functions"
  referenced_security_group_id = local.reminders.worker_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

resource "aws_lambda_function" "worker" {
  function_name    = "${var.name}-ingest-worker"
  role             = aws_iam_role.worker.arn
  runtime          = "python3.13"
  handler          = "ingest.handler"
  filename         = data.archive_file.worker.output_path
  source_code_hash = data.archive_file.worker.output_base64sha256
  timeout          = 15
  memory_size      = 256

  # The same settings as the web app: same database, cache, queue and schedule group.
  environment {
    variables = merge(local.lb.app_environment, { INTEGRATION_OWNER_EMAIL = var.owner_email })
  }

  vpc_config {
    subnet_ids         = local.network.private_subnet_ids
    security_group_ids = [local.reminders.worker_security_group_id]
  }

  depends_on = [aws_cloudwatch_log_group.worker, aws_iam_role_policy_attachment.worker]
}

resource "aws_lambda_event_source_mapping" "worker" {
  event_source_arn = aws_sqs_queue.ingest.arn
  function_name    = aws_lambda_function.worker.arn
  batch_size       = 1

  # However many alerts arrive, at most two database connections. The rest wait in the queue.
  scaling_config {
    maximum_concurrency = 2
  }

  depends_on = [aws_iam_role_policy.worker]
}
