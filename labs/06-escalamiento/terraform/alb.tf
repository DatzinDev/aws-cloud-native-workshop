resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "IT Tickets load balancer"
  vpc_id      = local.network.vpc_id
  tags        = { Name = "${var.name}-alb" }
}

# Plain HTTP, so only from your IP and only with demo accounts. Stage 08 puts HTTPS in front.
resource "aws_vpc_security_group_ingress_rule" "alb_from_me" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from my IP"
  cidr_ipv4         = var.allowed_cidr
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = local.network.app_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

# The instances keep the app's security group: it already reaches the database and the cache.
resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = local.network.app_security_group_id
  description                  = "Nginx from the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_lb" "app" {
  name            = var.name
  security_groups = [aws_security_group.alb.id]
  subnets         = local.network.public_subnet_ids
}

resource "aws_lb_target_group" "instances" {
  name                 = "${var.name}-ec2"
  vpc_id               = local.network.vpc_id
  target_type          = "instance"
  protocol             = "HTTP"
  port                 = 8080
  deregistration_delay = 30

  # Answers "is the process up?", not "are RDS and the cache up?". A database outage
  # must not make the load balancer throw away every healthy server.
  health_check {
    path    = "/api/health"
    matcher = "200"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  protocol          = "HTTP"
  port              = 80

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.instances.arn
  }
}
