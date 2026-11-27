# Ports used by both the VPC (SGs, NACLs) and the test instances. One place to change them.
locals {
  app_port = 8080 # ALB -> app
  db_port  = 5432 # app -> PostgreSQL
}

module "vpc" {
  source = "../../modules/vpc"

  name     = "dev"
  vpc_cidr = "10.10.0.0/16" # 65,536 IPs. See docs/milestone-02-networking/01-vpc.md for the CIDR plan.

  # Subnet plan: docs/milestone-02-networking/02-subnets.md
  azs = ["ap-southeast-2a", "ap-southeast-2b"]

  public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24"]   # 256 IPs each: ALB, NAT
  private_subnet_cidrs = ["10.10.16.0/20", "10.10.32.0/20"] # 4,096 IPs each: EKS nodes + pods
  data_subnet_cidrs    = ["10.10.64.0/24", "10.10.65.0/24"] # 256 IPs each: RDS

  # NAT plan: docs/milestone-02-networking/04-nat-gateway.md
  # COSTS MONEY while true (~USD 47/month for one NAT + its EIP). Set to false
  # and apply when you are not using it; private subnets then lose outbound internet.
  enable_nat_gateway = false
  single_nat_gateway = true # dev: one shared NAT. Prod would use false (one per AZ).

  # Security groups + NACLs: docs/milestone-02-networking/05-security-groups-nacls.md
  app_port = local.app_port
  db_port  = local.db_port

  # VPC endpoints: docs/milestone-02-networking/06-vpc-endpoints.md
  # S3 gateway endpoint is always on (free). Interface endpoints (SSM) COST MONEY
  # (~USD 57/month for 3 services x 2 AZs). Keep false unless you are testing them.
  enable_interface_endpoints = false
}

# Step 2.7: temporary test instances, one per tier. docs/milestone-02-networking/07-connectivity-test.md
# COSTS MONEY while enabled. Off unless you run: terraform apply -var enable_connectivity_test=true
# count on a module = create it 0 or 1 times.
module "connectivity_test" {
  source = "../../modules/connectivity-test"
  count  = var.enable_connectivity_test ? 1 : 0

  name   = "dev"
  vpc_id = module.vpc.vpc_id

  # Public + data in AZ a; private in AZ b, so its traffic crosses AZs to reach
  # the single NAT in AZ a and the data instance (tests cross-AZ routing).
  public_subnet_id  = module.vpc.public_subnet_ids["ap-southeast-2a"]
  private_subnet_id = module.vpc.private_subnet_ids["ap-southeast-2b"]
  data_subnet_id    = module.vpc.data_subnet_ids["ap-southeast-2a"]

  alb_security_group_id = module.vpc.alb_security_group_id
  app_security_group_id = module.vpc.app_security_group_id
  db_security_group_id  = module.vpc.db_security_group_id

  app_port = local.app_port
  db_port  = local.db_port
}
