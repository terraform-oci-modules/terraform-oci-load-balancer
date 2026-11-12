output "id" {
  description = "OCID of the load balancer"
  value       = module.lb.id
}

output "ip_addresses" {
  description = "IP addresses of the load balancer"
  value       = module.lb.ip_addresses
}

output "listeners" {
  description = "Curated listener attributes"
  value       = module.lb.listeners
}

output "backend_sets" {
  description = "Curated backend set attributes, with their backends"
  value       = module.lb.backend_sets
}

output "vcn_id" {
  description = "OCID of the supporting VCN"
  value       = module.vcn.vcn_id
}
