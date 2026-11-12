output "id" {
  description = "OCID of the load balancer"
  value       = module.lb.id
}

output "ip_addresses" {
  description = "IP addresses of the load balancer"
  value       = module.lb.ip_addresses
}

output "certificate_names" {
  description = "Certificate bundle names on the load balancer (never the material)"
  value       = module.lb.certificate_names
}

output "listeners" {
  description = "Curated listener attributes"
  value       = module.lb.listeners
}
