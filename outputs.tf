locals {
  # One shape for both types. The application load balancer reports no IP
  # version per address, so ip_version is null there.
  ip_address_details = local.is_lb ? [
    for ip in try(local.lb.ip_address_details, []) : {
      ip_address     = ip.ip_address
      is_public      = ip.is_public
      ip_version     = null
      reserved_ip_id = try(ip.reserved_ip[0].id, null)
    }
    ] : [
    for ip in try(local.nlb.ip_addresses, []) : {
      ip_address     = ip.ip_address
      is_public      = ip.is_public
      ip_version     = ip.ip_version
      reserved_ip_id = try(ip.reserved_ip[0].id, null)
    }
  ]
}

################################################################################
# Load balancer
################################################################################

output "id" {
  description = "OCID of the load balancer (application or network)"
  value       = local.load_balancer_id
}

output "load_balancer_type" {
  description = "The type that was created: application or network (null when create = false)"
  value       = var.create ? var.load_balancer_type : null
}

output "ip_addresses" {
  description = "IP addresses of the load balancer. OCI load balancers have no DNS name: point a DNS record at these"
  value       = [for ip in local.ip_address_details : ip.ip_address]
}

output "ip_address_details" {
  description = "Per-address details: ip_address, is_public, ip_version (network only) and reserved_ip_id"
  value       = local.ip_address_details
}

output "reserved_ip_ids" {
  description = "OCIDs of the reserved public IPs assigned to the load balancer"
  value       = compact([for ip in local.ip_address_details : ip.reserved_ip_id])
}

################################################################################
# Listeners and backend sets
################################################################################

output "listeners" {
  description = "Map of listener key => curated attributes (id, name, port, protocol, default_backend_set_name)"
  value = merge(
    {
      for k, l in oci_load_balancer_listener.this : k => {
        id                       = l.id
        name                     = l.name
        port                     = l.port
        protocol                 = l.protocol
        default_backend_set_name = l.default_backend_set_name
      }
    },
    {
      for k, l in oci_network_load_balancer_listener.this : k => {
        id                       = l.id
        name                     = l.name
        port                     = l.port
        protocol                 = l.protocol
        default_backend_set_name = l.default_backend_set_name
      }
    },
  )
}

output "backend_sets" {
  description = "Map of backend set key => curated attributes (id, name, policy, and backends: backend key => id, name, ip_address, target_id, port)"
  value = merge(
    {
      for k, s in oci_load_balancer_backend_set.this : k => {
        id     = s.id
        name   = s.name
        policy = s.policy
        backends = {
          for bk, b in oci_load_balancer_backend.this : split("/", bk)[1] => {
            id         = b.id
            name       = b.name
            ip_address = b.ip_address
            target_id  = null
            port       = b.port
          } if split("/", bk)[0] == k
        }
      }
    },
    {
      for k, s in oci_network_load_balancer_backend_set.this : k => {
        id     = s.id
        name   = s.name
        policy = s.policy
        backends = {
          for bk, b in oci_network_load_balancer_backend.this : split("/", bk)[1] => {
            id         = b.id
            name       = b.name
            ip_address = b.ip_address
            target_id  = b.target_id
            port       = b.port
          } if split("/", bk)[0] == k
        }
      }
    },
  )
}

################################################################################
# Routing (application)
################################################################################

output "hostnames" {
  description = "Map of hostname key => curated attributes (id, name, hostname)"
  value = {
    for k, h in oci_load_balancer_hostname.this : k => {
      id       = h.id
      name     = h.name
      hostname = h.hostname
    }
  }
}

output "rule_sets" {
  description = "Map of rule set key => curated attributes (id, name)"
  value = {
    for k, r in oci_load_balancer_rule_set.this : k => {
      id   = r.id
      name = r.name
    }
  }
}

output "routing_policies" {
  description = "Map of routing policy key => curated attributes (id, name)"
  value = {
    for k, r in oci_load_balancer_load_balancer_routing_policy.this : k => {
      id   = r.id
      name = r.name
    }
  }
}

################################################################################
# Certificates (application)
################################################################################

output "certificate_names" {
  description = "Map of certificate key => certificate bundle name on the load balancer. Never the certificate material"
  value       = { for k, c in oci_load_balancer_certificate.this : k => c.certificate_name }
}

output "ssl_cipher_suites" {
  description = "Map of cipher suite key => curated attributes (id, name)"
  value = {
    for k, c in oci_load_balancer_ssl_cipher_suite.this : k => {
      id   = c.id
      name = c.name
    }
  }
}
