###############################################################################
# Step 2.5a: Security groups (stateful, attached to network interfaces).
#
# The SG chain: each tier only accepts traffic from the tier in front of it,
# referenced by SECURITY GROUP ID, not by CIDR.
#
#   internet --443/80--> [alb-sg] --app_port--> [app-sg] --db_port--> [db-sg]
#
# Stateful = return traffic is allowed automatically. A rule is only needed
# for the side that STARTS the connection.
#
# Rules use the standalone aws_vpc_security_group_ingress_rule /
# aws_vpc_security_group_egress_rule resources (one resource per rule).
# They avoid a dependency cycle (alb references app, app references alb)
# and let each rule change without touching the others.
#
# Note: when Terraform creates an aws_security_group, it REMOVES the allow-all
# egress rule AWS adds by default. Only the rules below exist.
###############################################################################

# Adopt the VPC's default SG and strip ALL its rules (no blocks = no rules).
# Anything accidentally launched with the default SG gets no network access.
# This is CIS AWS Benchmark / Security Hub control EC2.2.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-default-sg-DO-NOT-USE" })
}

# ---------------------------------------------------------------------------
# ALB tier (public subnets)
# ---------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.name}-alb-sg"
  description = "ALB: HTTP/HTTPS from the internet, forwards only to the app tier"
  vpc_id      = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-alb-sg"
    Tier = "public"
  })
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (ALB will redirect to HTTPS)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# The ALB may only talk to the app tier, on the app port (forwarding + health checks).
resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward to app tier"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

# ---------------------------------------------------------------------------
# App tier (private subnets)
# ---------------------------------------------------------------------------
resource "aws_security_group" "app" {
  name        = "${var.name}-app-sg"
  description = "App: accepts the app port from the ALB only"
  vpc_id      = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-app-sg"
    Tier = "private"
  })
}

# Source is the ALB's SG, not a CIDR: only network interfaces that carry alb-sg
# can connect, wherever their IP is.
resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "App port from ALB"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

# Outbound anywhere: OS updates and AWS APIs (via NAT or endpoints), and the DB.
# Tighten later (e.g. 443 only + db_port) once you know what the app needs.
resource "aws_vpc_security_group_egress_rule" "app_all_out" {
  security_group_id = aws_security_group.app.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1" # all protocols; ports are not set for -1
}

# ---------------------------------------------------------------------------
# Data tier (data subnets)
# ---------------------------------------------------------------------------
resource "aws_security_group" "db" {
  name        = "${var.name}-db-sg"
  description = "DB: accepts the DB port from the app tier only; no outbound"
  vpc_id      = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-db-sg"
    Tier = "data"
  })
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "DB port from app tier"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
}

# No egress rules on purpose. Replies to the app still flow (stateful),
# but the DB can never START a connection to anything.
