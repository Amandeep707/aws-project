output "vpc_id" {
  value = module.vpc.vpc_id
}

output "vpc_cidr" {
  value = module.vpc.vpc_cidr
}

output "default_route_table_id" {
  value = module.vpc.default_route_table_id
}

output "default_network_acl_id" {
  value = module.vpc.default_network_acl_id
}

output "default_security_group_id" {
  value = module.vpc.default_security_group_id
}

output "public_subnet_ids" {
  value = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "data_subnet_ids" {
  value = module.vpc.data_subnet_ids
}

output "internet_gateway_id" {
  value = module.vpc.internet_gateway_id
}

output "public_route_table_id" {
  value = module.vpc.public_route_table_id
}

output "nat_gateway_ids" {
  value = module.vpc.nat_gateway_ids
}

output "nat_public_ips" {
  value = module.vpc.nat_public_ips
}

output "private_route_table_ids" {
  value = module.vpc.private_route_table_ids
}

output "data_route_table_id" {
  value = module.vpc.data_route_table_id
}

output "alb_security_group_id" {
  value = module.vpc.alb_security_group_id
}

output "app_security_group_id" {
  value = module.vpc.app_security_group_id
}

output "db_security_group_id" {
  value = module.vpc.db_security_group_id
}

output "network_acl_ids" {
  value = module.vpc.network_acl_ids
}

output "s3_gateway_endpoint_id" {
  value = module.vpc.s3_gateway_endpoint_id
}

output "s3_prefix_list_id" {
  value = module.vpc.s3_prefix_list_id
}

output "vpc_endpoints_security_group_id" {
  value = module.vpc.vpc_endpoints_security_group_id
}

output "interface_endpoint_ids" {
  value = module.vpc.interface_endpoint_ids
}

# Step 2.7 test instances. null when enable_connectivity_test = false.
# one() turns the 0-or-1 element list from count into the value or null.
output "conntest_instance_ids" {
  value = one(module.connectivity_test[*].instance_ids)
}

output "conntest_private_ips" {
  value = one(module.connectivity_test[*].private_ips)
}

output "conntest_public_ip" {
  value = one(module.connectivity_test[*].public_ip)
}
