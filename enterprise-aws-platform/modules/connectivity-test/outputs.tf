output "instance_ids" {
  description = "Test instance IDs keyed by tier (public, private, data)."
  value       = { for tier, i in aws_instance.this : tier => i.id }
}

output "private_ips" {
  description = "Test instance private IPs keyed by tier."
  value       = { for tier, i in aws_instance.this : tier => i.private_ip }
}

output "public_ip" {
  description = "Public IP of the public test instance (the others have none)."
  value       = aws_instance.this["public"].public_ip
}
