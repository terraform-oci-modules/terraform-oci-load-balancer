output "id" {
  description = "OCID of the network load balancer"
  value       = module.nlb.id
}

output "ip_address_details" {
  description = "IP addresses of the network load balancer, with IP version and visibility"
  value       = module.nlb.ip_address_details
}

output "listeners" {
  description = "Curated listener attributes"
  value       = module.nlb.listeners
}

output "backend_sets" {
  description = "Curated backend set attributes, with their backends"
  value       = module.nlb.backend_sets
}

output "vcn_id" {
  description = "OCID of the supporting VCN"
  value       = module.vcn.vcn_id
}
