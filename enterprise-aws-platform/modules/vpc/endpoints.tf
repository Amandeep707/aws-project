###############################################################################
# Step 2.6: VPC endpoints. Reach AWS services privately, without the NAT or IGW.
#
# Two kinds:
#   Gateway endpoint   (S3, DynamoDB only): adds a route (prefix list -> vpce)
#                      to route tables. FREE. No ENI, no SG, no DNS change.
#   Interface endpoint (most other services): an ENI with a private IP in each
#                      chosen subnet, protected by an SG. Private DNS makes the
#                      normal service hostname (ssm.ap-southeast-2.amazonaws.com)
#                      resolve to that private IP. COSTS MONEY per endpoint per AZ.
###############################################################################

data "aws_region" "current" {}

# ---------------------------------------------------------------------------
# S3 gateway endpoint (free)
# ---------------------------------------------------------------------------
# Adds a route "pl-xxxx (S3 IP ranges) -> vpce-xxxx" to each private route table.
# The prefix list is more specific than 0.0.0.0/0, so S3 traffic takes the
# endpoint instead of the NAT: no NAT data charges, and it works with the NAT off.
#
# Not attached to the data route table: the data tier has no outbound access on purpose.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = values(aws_route_table.private)[*].id

  # No policy set = default full access ("*"). See the doc for restricting it.

  tags = merge(var.tags, { Name = "${var.name}-vpce-s3" })
}

# ---------------------------------------------------------------------------
# Interface endpoints (cost money, off by default)
# ---------------------------------------------------------------------------

# SG on the endpoint ENIs: HTTPS from anywhere inside the VPC.
# Created always (SGs are free) so turning endpoints on/off doesn't churn it.
resource "aws_security_group" "vpc_endpoints" {
  name        = "${var.name}-vpce-sg"
  description = "Interface VPC endpoints: HTTPS from inside the VPC"
  vpc_id      = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-vpce-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "vpce_https" {
  security_group_id = aws_security_group.vpc_endpoints.id
  description       = "HTTPS from the VPC"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
# No egress rule: the endpoint only answers requests (stateful SG).

# One endpoint per service, each with an ENI in every private subnet (one per AZ).
# COST: ~USD 0.013/hour per endpoint per AZ + ~USD 0.01/GB.
#   3 services x 2 AZs = 6 ENIs = ~USD 0.08/hour (~USD 57/month).
resource "aws_vpc_endpoint" "interface" {
  for_each = var.enable_interface_endpoints ? toset(var.interface_endpoint_services) : toset([])

  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${data.aws_region.current.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = values(aws_subnet.private)[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true # needs enable_dns_support + enable_dns_hostnames on the VPC (step 2.1)

  tags = merge(var.tags, { Name = "${var.name}-vpce-${each.key}" })
}
