output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

# AWS creates these automatically with every VPC. Exposed so you can inspect them.
output "default_route_table_id" {
  description = "Main route table AWS auto-created (subnets with no explicit association use it)."
  value       = aws_vpc.this.main_route_table_id
}

output "default_network_acl_id" {
  description = "Default NACL AWS auto-created (allows all in/out)."
  value       = aws_vpc.this.default_network_acl_id
}

output "default_security_group_id" {
  description = "Default security group AWS auto-created."
  value       = aws_vpc.this.default_security_group_id
}

# Subnet IDs keyed by AZ, e.g. { "ap-southeast-2a" = "subnet-0abc..." }.
output "public_subnet_ids" {
  description = "Public subnet IDs, keyed by AZ."
  value       = { for az, s in aws_subnet.public : az => s.id }
}

output "private_subnet_ids" {
  description = "Private subnet IDs, keyed by AZ."
  value       = { for az, s in aws_subnet.private : az => s.id }
}

output "data_subnet_ids" {
  description = "Data subnet IDs, keyed by AZ."
  value       = { for az, s in aws_subnet.data : az => s.id }
}

output "internet_gateway_id" {
  description = "ID of the Internet Gateway."
  value       = aws_internet_gateway.this.id
}

output "public_route_table_id" {
  description = "Route table used by all public subnets (0.0.0.0/0 -> IGW)."
  value       = aws_route_table.public.id
}

output "nat_gateway_ids" {
  description = "NAT gateway IDs, keyed by AZ (empty when enable_nat_gateway = false)."
  value       = { for az, n in aws_nat_gateway.this : az => n.id }
}

output "nat_public_ips" {
  description = "Public IPs the private subnets appear as on the internet, keyed by AZ."
  value       = { for az, e in aws_eip.nat : az => e.public_ip }
}

output "private_route_table_ids" {
  description = "Private route table IDs, keyed by AZ."
  value       = { for az, rt in aws_route_table.private : az => rt.id }
}

output "data_route_table_id" {
  description = "Route table used by all data subnets (local route only)."
  value       = aws_route_table.data.id
}

output "alb_security_group_id" {
  description = "SG for the ALB: 80/443 from the internet, egress to app SG only."
  value       = aws_security_group.alb.id
}

output "app_security_group_id" {
  description = "SG for app instances / EKS nodes: app_port from ALB SG only."
  value       = aws_security_group.app.id
}

output "db_security_group_id" {
  description = "SG for databases: db_port from app SG only, no egress."
  value       = aws_security_group.db.id
}

output "s3_gateway_endpoint_id" {
  description = "ID of the S3 gateway endpoint."
  value       = aws_vpc_endpoint.s3.id
}

output "s3_prefix_list_id" {
  description = "AWS-managed prefix list of S3 IP ranges (the destination of the endpoint route)."
  value       = aws_vpc_endpoint.s3.prefix_list_id
}

output "vpc_endpoints_security_group_id" {
  description = "SG attached to interface endpoint ENIs."
  value       = aws_security_group.vpc_endpoints.id
}

output "interface_endpoint_ids" {
  description = "Interface endpoint IDs keyed by service (empty when enable_interface_endpoints = false)."
  value       = { for svc, e in aws_vpc_endpoint.interface : svc => e.id }
}

output "network_acl_ids" {
  description = "NACL IDs per tier."
  value = {
    public  = aws_network_acl.public.id
    private = aws_network_acl.private.id
    data    = aws_network_acl.data.id
  }
}
