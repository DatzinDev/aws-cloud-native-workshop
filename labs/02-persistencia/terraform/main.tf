# Network, security group and role created by stage 01.
data "terraform_remote_state" "ec2" {
  backend = "local"

  config = {
    path = "${path.module}/../../01-ec2/terraform/terraform.tfstate"
  }
}

locals {
  ec2 = data.terraform_remote_state.ec2.outputs
}

# --- Attachments ---

resource "aws_s3_bucket" "attachments" {
  bucket_prefix = "${var.name}-"
  force_destroy = true # Lab only: destroy also deletes the files.
}

resource "aws_s3_bucket_public_access_block" "attachments" {
  bucket = aws_s3_bucket.attachments.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# --- Database credentials ---
# Ephemeral and write-only (_wo) values never reach the state or the plan.

ephemeral "random_password" "db" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "db" {
  name_prefix             = "${var.name}-db-"
  recovery_window_in_days = 0 # Lab only: delete immediately.
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string_wo = jsonencode({
    username = "tickets"
    password = ephemeral.random_password.db.result
  })
  secret_string_wo_version = 1
}

# Read back what was stored, so RDS and the secret always match.
ephemeral "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret_version.db.secret_id
}

# --- Database ---

resource "aws_security_group" "db" {
  name        = "${var.name}-db"
  description = "IT Tickets database"
  vpc_id      = local.ec2.vpc_id
  tags        = { Name = "${var.name}-db" }
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from the app"
  referenced_security_group_id = local.ec2.app_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_subnet_group" "main" {
  name       = var.name
  subnet_ids = local.ec2.private_subnet_ids
}

resource "aws_db_instance" "main" {
  identifier     = var.name
  engine         = "postgres"
  engine_version = "17"
  instance_class = "db.t4g.micro"
  db_name        = "tickets"

  username            = "tickets"
  password_wo         = jsondecode(ephemeral.aws_secretsmanager_secret_version.db.secret_string).password
  password_wo_version = aws_secretsmanager_secret_version.db.secret_string_wo_version

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_subnet_group_name    = aws_db_subnet_group.main.name
  vpc_security_group_ids  = [aws_security_group.db.id]
  publicly_accessible     = false
  multi_az                = false
  backup_retention_period = 1

  skip_final_snapshot      = true # Lab only: destroy deletes the data.
  delete_automated_backups = true
}

# --- Permissions for the app's role ---

data "aws_iam_policy_document" "app" {
  statement {
    sid       = "Attachments"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.attachments.arn}/attachments/*"]
  }

  statement {
    sid       = "DatabaseSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.db.arn]
  }
}

# A standalone policy, so later roles (the ECS task, the Lambda worker) can reuse it.
resource "aws_iam_policy" "app" {
  name   = "${var.name}-data"
  policy = data.aws_iam_policy_document.app.json
}

resource "aws_iam_role_policy_attachment" "ec2" {
  role       = local.ec2.app_role_name
  policy_arn = aws_iam_policy.app.arn
}
