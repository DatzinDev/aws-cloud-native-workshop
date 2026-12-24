# The app's role, created by stage 01.
data "terraform_remote_state" "ec2" {
  backend = "local"

  config = {
    path = "${path.module}/../../01-ec2/terraform/terraform.tfstate"
  }
}

# --- Email ---

resource "aws_sesv2_email_identity" "me" {
  email_identity = var.notify_email
}

# --- Queues ---

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.name}-dlq"
  message_retention_seconds = 1209600 # 14 days, to have time to investigate.
}

resource "aws_sqs_queue" "notifications" {
  name                       = "${var.name}-notifications"
  visibility_timeout_seconds = 60 # Six times the Lambda timeout.

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
}

# --- Worker ---

# Run ../lambda/build.sh first: it fills this folder with the app, its libraries and the handler.
data "archive_file" "worker" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/build"
  output_path = "${path.module}/worker.zip"
  excludes    = ["__pycache__"]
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

resource "aws_iam_role" "worker" {
  name               = "${var.name}-worker"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

data "aws_iam_policy_document" "worker" {
  statement {
    sid       = "ReadQueue"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
    resources = [aws_sqs_queue.notifications.arn]
  }

  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [aws_cloudwatch_log_group.worker.arn, "${aws_cloudwatch_log_group.worker.arn}:*"]
  }

  # Only from our address.
  statement {
    sid       = "SendEmail"
    actions   = ["ses:SendEmail"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "ses:FromAddress"
      values   = [var.notify_email]
    }
  }

  # Stage 05: the worker checks the ticket in the database before sending a reminder.
  dynamic "statement" {
    for_each = var.worker_database[*]

    content {
      sid       = "DatabaseSecret"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [statement.value.db_secret_arn]
    }
  }
}

# A function inside a VPC needs to create its network interfaces there.
resource "aws_iam_role_policy_attachment" "worker_vpc" {
  count = var.worker_database == null ? 0 : 1

  role       = aws_iam_role.worker.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "worker" {
  name   = "worker"
  role   = aws_iam_role.worker.id
  policy = data.aws_iam_policy_document.worker.json
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/aws/lambda/${var.name}-worker"
  retention_in_days = 7
}

resource "aws_lambda_function" "worker" {
  function_name    = "${var.name}-worker"
  role             = aws_iam_role.worker.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.worker.output_path
  source_code_hash = data.archive_file.worker.output_base64sha256
  timeout          = 10
  memory_size      = 256

  environment {
    variables = merge(
      { SENDER_EMAIL = var.notify_email },
      var.worker_database == null ? {} : {
        DB_HOST       = var.worker_database.db_host
        DB_NAME       = "tickets"
        DB_SECRET_ARN = var.worker_database.db_secret_arn
        PGSSLMODE     = "require"
      },
    )
  }

  dynamic "vpc_config" {
    for_each = var.worker_database[*]

    content {
      subnet_ids         = vpc_config.value.subnet_ids
      security_group_ids = [vpc_config.value.security_group_id]
    }
  }

  depends_on = [aws_cloudwatch_log_group.worker, aws_iam_role_policy_attachment.worker_vpc]
}

resource "aws_lambda_event_source_mapping" "worker" {
  event_source_arn = aws_sqs_queue.notifications.arn
  function_name    = aws_lambda_function.worker.arn
  batch_size       = 1 # One failure never repeats another ticket's email.

  # At most two copies at once: a burst of messages must not open a burst of database connections.
  scaling_config {
    maximum_concurrency = 2
  }

  depends_on = [aws_iam_role_policy.worker]
}

# --- Permission for the app ---
# A standalone policy, so later roles (the ECS task, the ingest worker) can reuse it.

resource "aws_iam_policy" "events" {
  name = "${var.name}-events"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "QueueEmail"
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.notifications.arn
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ec2" {
  role       = data.terraform_remote_state.ec2.outputs.app_role_name
  policy_arn = aws_iam_policy.events.arn
}

# --- Alarm ---

resource "aws_cloudwatch_metric_alarm" "dlq" {
  alarm_name          = "${var.name}-dlq"
  alarm_description   = "Hay notificaciones que no se pudieron enviar."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.dlq.name }
  statistic           = "Maximum"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  period              = 60
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
}
