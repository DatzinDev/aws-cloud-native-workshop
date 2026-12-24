# Network and the app's security group, created by stage 01.
data "terraform_remote_state" "ec2" {
  backend = "local"

  config = {
    path = "${path.module}/../../01-ec2/terraform/terraform.tfstate"
  }
}

locals {
  ec2 = data.terraform_remote_state.ec2.outputs
}

resource "aws_security_group" "cache" {
  name        = "${var.name}-cache"
  description = "IT Tickets cache"
  vpc_id      = local.ec2.vpc_id
  tags        = { Name = "${var.name}-cache" }
}

resource "aws_vpc_security_group_ingress_rule" "cache_from_app" {
  security_group_id            = aws_security_group.cache.id
  description                  = "Redis from the app"
  referenced_security_group_id = local.ec2.app_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

resource "aws_elasticache_subnet_group" "main" {
  name       = var.name
  subnet_ids = local.ec2.private_subnet_ids
}

# One small node. A cache holds nothing we cannot rebuild, so the lab skips replicas and backups.
resource "aws_elasticache_replication_group" "main" {
  replication_group_id = var.name
  description          = "IT Tickets cache"
  engine               = "redis"
  engine_version       = "7.1"
  node_type            = "cache.t4g.micro"
  num_cache_clusters   = 1

  subnet_group_name          = aws_elasticache_subnet_group.main.name
  security_group_ids         = [aws_security_group.cache.id]
  transit_encryption_enabled = true
  at_rest_encryption_enabled = true
  apply_immediately          = true
}

locals {
  # rediss:// (two s) means TLS.
  redis_url = "rediss://${aws_elasticache_replication_group.main.primary_endpoint_address}:6379/0"
}
