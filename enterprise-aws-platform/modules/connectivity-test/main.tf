###############################################################################
# Step 2.7: connectivity test instances. TEMPORARY: create, test, destroy.
#
# One small instance per tier, each wearing the REAL tier security group,
# so the tests exercise the actual routes, SGs and NACLs from step 2.3-2.6:
#
#   public  instance  public subnet   alb-sg + egress-sg   listens :80
#   private instance  private subnet  app-sg               listens :app_port
#   data    instance  data subnet     db-sg                listens :db_port
#
# Access: SSM Session Manager only. No SSH, no key pair, no port 22.
# COST: ~USD 0.013/hour per t3.micro + EBS + public IPv4 on the public one.
###############################################################################

# Latest Amazon Linux 2023 AMI, published by AWS as a public SSM parameter.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------------------
# IAM: instance role so the SSM agent can register (and a tiny S3 permission
# to test the S3 gateway endpoint). Credentials come from the instance
# metadata service. Nothing is stored on disk.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "this" {
  name = "${var.name}-conntest-ec2-role"

  # Trust policy: only the EC2 service may assume this role.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

# AWS-managed policy with what the SSM agent needs (Session Manager, Run Command).
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Just enough to run "aws s3 ls" (list bucket names) for the endpoint test.
resource "aws_iam_role_policy" "s3_list" {
  name = "s3-list-buckets"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:ListAllMyBuckets"
      Resource = "*"
    }]
  })
}

# EC2 attaches roles through an instance profile (a container for one role).
resource "aws_iam_instance_profile" "this" {
  name = "${var.name}-conntest-ec2-profile"
  role = aws_iam_role.this.name

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Extra SG for the public instance only. alb-sg only allows egress to the app
# port, so the public instance also needs general egress (SSM, internet tests).
# ---------------------------------------------------------------------------
resource "aws_security_group" "public_egress" {
  name        = "${var.name}-conntest-public-egress-sg"
  description = "Connectivity test: all outbound for the public test instance"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name}-conntest-public-egress-sg" })
}

resource "aws_vpc_security_group_egress_rule" "public_all_out" {
  security_group_id = aws_security_group.public_egress.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---------------------------------------------------------------------------
# The three instances
# ---------------------------------------------------------------------------
locals {
  instances = {
    public = {
      subnet_id = var.public_subnet_id
      sg_ids    = [var.alb_security_group_id, aws_security_group.public_egress.id]
      port      = 80
    }
    private = {
      subnet_id = var.private_subnet_id
      sg_ids    = [var.app_security_group_id]
      port      = var.app_port
    }
    data = {
      subnet_id = var.data_subnet_id
      sg_ids    = [var.db_security_group_id]
      port      = var.db_port
    }
  }
}

resource "aws_instance" "this" {
  for_each = local.instances

  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = each.value.subnet_id
  vpc_security_group_ids = each.value.sg_ids
  iam_instance_profile   = aws_iam_instance_profile.this.name

  # The public IP comes from the subnet setting (map_public_ip_on_launch, step 2.2):
  # only the public subnet hands one out.

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    name = var.name
    tier = each.key
    port = each.value.port
  })

  # IMDSv2 only: metadata requests need a session token (blocks SSRF credential theft).
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  tags = merge(var.tags, {
    Name = "${var.name}-conntest-${each.key}"
    Tier = each.key
  })

  # A new AL2023 AMI is published every few weeks. Without this, the next plan
  # would want to REPLACE the instances just because the parameter changed.
  lifecycle {
    ignore_changes = [ami]
  }
}
