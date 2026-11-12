output "id" {
  description = "OCID of the load balancer"
  value       = module.lb.id
}

output "ip_addresses" {
  description = "IP addresses of the load balancer (the reserved public IP)"
  value       = module.lb.ip_addresses
}

output "reserved_ip_ids" {
  description = "OCIDs of the reserved public IPs on the load balancer"
  value       = module.lb.reserved_ip_ids
}

output "listeners" {
  description = "Curated listener attributes"
  value       = module.lb.listeners
}

output "backend_sets" {
  description = "Curated backend set attributes, with their backends"
  value       = module.lb.backend_sets
}

output "hostnames" {
  description = "Curated hostname attributes"
  value       = module.lb.hostnames
}

output "rule_sets" {
  description = "Curated rule set attributes"
  value       = module.lb.rule_sets
}

output "routing_policies" {
  description = "Curated routing policy attributes"
  value       = module.lb.routing_policies
}
