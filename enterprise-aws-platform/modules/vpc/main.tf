###############################################################################
# VPC module
#
# Step 2.1: the VPC itself. Subnets, gateways and routes get added in later steps.
###############################################################################

resource "aws_vpc" "this" {
  # The private IP range for the whole network. Every subnet is carved from it.
  cidr_block = var.vpc_cidr

  # DNS resolution via the Amazon-provided resolver (VPC CIDR base + 2, e.g. 10.10.0.2).
  enable_dns_support = true

  # Give instances DNS hostnames (ip-10-10-1-5.ap-southeast-2.compute.internal).
  # Needed later for interface VPC endpoints (private DNS) and EKS.
  enable_dns_hostnames = true

  tags = merge(var.tags, { Name = "${var.name}-vpc" })
}

###############################################################################
# Step 2.2: subnets. Three tiers, one subnet per AZ in each tier.
#
# for_each over a map keyed by AZ name (zipmap(azs, cidrs)), e.g.
#   { "ap-southeast-2a" = "10.10.0.0/24", "ap-southeast-2b" = "10.10.1.0/24" }
# Keys are stable: adding or removing an AZ never shifts the other subnets
# (count would renumber them and force replacements).
#
# A subnet with no explicit route table association uses the main route table
# (local route only). Public subnets get their own route table in step 2.3 below.
###############################################################################

# Public tier: load balancers, NAT gateway, bastion. Will route to the IGW (step 2.3).
resource "aws_subnet" "public" {
  for_each = zipmap(var.azs, var.public_subnet_cidrs)

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value

  # Instances launched here get a public IPv4 automatically.
  # Note: AWS charges for every public IPv4 address (~USD 0.005/hour).
  map_public_ip_on_launch = true

  tags = merge(var.tags, {
    Name = "${var.name}-public-${each.key}"
    Tier = "public"
  })
}

# Private tier: app servers, EKS nodes and pods. Will route out via NAT (step 2.4).
resource "aws_subnet" "private" {
  for_each = zipmap(var.azs, var.private_subnet_cidrs)

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value

  tags = merge(var.tags, {
    Name = "${var.name}-private-${each.key}"
    Tier = "private"
  })
}

# Data tier: databases and caches. No internet route ever, only the local route.
resource "aws_subnet" "data" {
  for_each = zipmap(var.azs, var.data_subnet_cidrs)

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value

  tags = merge(var.tags, {
    Name = "${var.name}-data-${each.key}"
    Tier = "data"
  })
}

###############################################################################
# Step 2.3: Internet Gateway + public route table.
#
# Three pieces together make a subnet "public":
#   1. an Internet Gateway attached to the VPC         (aws_internet_gateway)
#   2. a route 0.0.0.0/0 -> IGW in a route table       (aws_route_table + aws_route)
#   3. that route table associated with the subnet     (aws_route_table_association)
# Instances also need a public IP (map_public_ip_on_launch above).
#
# Private and data subnets are NOT associated here. They get their own route
# tables in step 2.4 below.
###############################################################################

# The VPC's door to the internet. One per VPC, highly available by design
# (not tied to an AZ), no bandwidth limit, and free.
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-igw" })
}

# One route table shared by all public subnets. The IGW is regional, so every
# AZ can use the same table. The "local" route (VPC CIDR) is added by AWS automatically.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-public-rt"
    Tier = "public"
  })
}

# Default route: anything not inside the VPC goes to the Internet Gateway.
# A separate aws_route resource (not an inline route block) so later steps can
# add routes to this table without Terraform fighting over them.
resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

# Attach the public route table to each public subnet (one association per AZ).
resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

###############################################################################
# Step 2.4: NAT gateway + private route tables, and an explicit data route table.
#
# NAT gateway = outbound-only internet for private subnets. It lives in a
# PUBLIC subnet, has an Elastic IP, and sends its own traffic out via the IGW.
#   private instance -> private RT (0.0.0.0/0 -> NAT) -> NAT in public subnet
#                    -> public RT (0.0.0.0/0 -> IGW) -> internet
#
# COST: each NAT gateway is ~USD 0.059/hour (~USD 43/month) + ~USD 0.059/GB
# processed, plus its Elastic IP ~USD 0.005/hour. Turn it off with
# enable_nat_gateway = false when you are not using it.
###############################################################################

locals {
  # AZs that get a NAT gateway:
  #   enable_nat_gateway = false              -> []                   (no cost)
  #   single_nat_gateway = true  (cheap)      -> [first AZ]           (1 NAT)
  #   single_nat_gateway = false (HA)         -> every AZ             (1 NAT per AZ)
  nat_azs = var.enable_nat_gateway ? (var.single_nat_gateway ? [var.azs[0]] : var.azs) : []
}

# Static public IP for each NAT gateway. Every outbound connection from the
# private subnets appears to come from this address (useful for allow-lists).
resource "aws_eip" "nat" {
  for_each = toset(local.nat_azs)

  domain = "vpc"

  tags = merge(var.tags, { Name = "${var.name}-nat-eip-${each.key}" })

  # An EIP for a NAT only works once the VPC has an IGW.
  depends_on = [aws_internet_gateway.this]
}

# The NAT gateway sits in the PUBLIC subnet of the same AZ.
resource "aws_nat_gateway" "this" {
  for_each = toset(local.nat_azs)

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id

  tags = merge(var.tags, { Name = "${var.name}-nat-${each.key}" })

  # The NAT is useless until the IGW exists. Not referenced directly, so state it.
  depends_on = [aws_internet_gateway.this]
}

# One private route table PER AZ, even with a single NAT. Then switching to
# one-NAT-per-AZ only changes the route targets, not the tables or associations.
resource "aws_route_table" "private" {
  for_each = aws_subnet.private

  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-private-rt-${each.key}"
    Tier = "private"
  })
}

# Default route for each private route table -> NAT gateway.
# Single NAT: every AZ points at the NAT in the first AZ.
# Per-AZ NAT: each AZ points at its own NAT (an AZ outage only affects that AZ).
resource "aws_route" "private_nat" {
  for_each = var.enable_nat_gateway ? toset(var.azs) : toset([])

  route_table_id         = aws_route_table.private[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[var.single_nat_gateway ? var.azs[0] : each.key].id
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private[each.key].id
}

# Data tier: its own route table with ONLY the local route (no 0.0.0.0/0 ever).
# Associated explicitly so the data subnets no longer depend on the main
# route table. If someone adds an internet route to the main table, the data tier is unaffected.
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-data-rt"
    Tier = "data"
  })
}

resource "aws_route_table_association" "data" {
  for_each = aws_subnet.data

  subnet_id      = each.value.id
  route_table_id = aws_route_table.data.id
}
