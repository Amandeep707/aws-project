###############################################################################
# Step 2.5b: Network ACLs (stateless, attached to subnets).
#
# A second, coarser layer under the security groups. Differences from SGs:
#   - STATELESS: return traffic is NOT automatic. Every allowed request needs
#     a matching rule for its reply, usually on the ephemeral ports.
#   - Rules are evaluated in rule_no order and the FIRST match wins.
#   - Can DENY (SGs can only allow). Implicit "*" deny-all at the end.
#   - Apply to a whole subnet, not to an instance.
#
# Ephemeral ports: the client side of a TCP connection uses a random high port
# (Linux 32768-60999, NAT gateway 1024-65535). Replies go back to that port,
# so NACLs must allow 1024-65535 for return traffic.
#
# Rules are inline blocks: the NACL owns its full rule set (nothing else
# should add NACL rules). Rule numbers step by 10 to leave room for inserts.
###############################################################################

locals {
  ephemeral_from = 1024
  ephemeral_to   = 65535
}

# ---------------------------------------------------------------------------
# Public subnets: ALB + NAT gateway
# ---------------------------------------------------------------------------
resource "aws_network_acl" "public" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = values(aws_subnet.public)[*].id

  # Anything from inside the VPC (private instances sending traffic to the NAT, ALB health checks).
  ingress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    cidr_block = var.vpc_cidr
    from_port  = 0
    to_port    = 0
  }

  ingress {
    rule_no    = 110
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 443
    to_port    = 443
  }

  ingress {
    rule_no    = 120
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 80
    to_port    = 80
  }

  # Replies from the internet to connections started from inside
  # (NAT gateway traffic, instance updates). Required because NACLs are stateless.
  ingress {
    rule_no    = 130
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = local.ephemeral_from
    to_port    = local.ephemeral_to
  }

  # Outbound: everything (requests to the internet, replies to clients on their ephemeral ports).
  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }

  tags = merge(var.tags, {
    Name = "${var.name}-public-nacl"
    Tier = "public"
  })
}

# ---------------------------------------------------------------------------
# Private subnets: app servers / EKS nodes
# ---------------------------------------------------------------------------
resource "aws_network_acl" "private" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = values(aws_subnet.private)[*].id

  # Anything from inside the VPC (ALB to app, app to app, DB replies).
  ingress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    cidr_block = var.vpc_cidr
    from_port  = 0
    to_port    = 0
  }

  # Replies from the internet (via the NAT) to connections the app started.
  # Nothing from the internet can START a connection here anyway: no route in, no public IPs.
  ingress {
    rule_no    = 110
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = local.ephemeral_from
    to_port    = local.ephemeral_to
  }

  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }

  tags = merge(var.tags, {
    Name = "${var.name}-private-nacl"
    Tier = "private"
  })
}

# ---------------------------------------------------------------------------
# Data subnets: the strictest. Only the private subnets, only the DB port.
# ---------------------------------------------------------------------------
resource "aws_network_acl" "data" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = values(aws_subnet.data)[*].id

  # One rule per private subnet CIDR: DB port in.
  # dynamic block = generate one ingress block per list item
  # (ingress.key = list index, ingress.value = the CIDR).
  dynamic "ingress" {
    for_each = var.private_subnet_cidrs
    content {
      rule_no    = 100 + ingress.key * 10
      action     = "allow"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = var.db_port
      to_port    = var.db_port
    }
  }

  # Replies back to the app's ephemeral ports. Without this rule, the app could
  # connect but never get an answer. That is what stateless means.
  dynamic "egress" {
    for_each = var.private_subnet_cidrs
    content {
      rule_no    = 100 + egress.key * 10
      action     = "allow"
      protocol   = "tcp"
      cidr_block = egress.value
      from_port  = local.ephemeral_from
      to_port    = local.ephemeral_to
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name}-data-nacl"
    Tier = "data"
  })
}
