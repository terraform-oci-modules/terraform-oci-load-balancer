locals {
  is_lb  = var.load_balancer_type == "application"
  is_nlb = var.load_balancer_type == "network"

  create_lb  = var.create && local.is_lb
  create_nlb = var.create && local.is_nlb

  # The flexible shape is the only one the Load Balancing service offers.
  lb_shape = "flexible"
  lb_shape_details = coalesce(var.shape_details, {
    minimum_bandwidth_in_mbps = 10
    maximum_bandwidth_in_mbps = 10
  })

  # certificates is a sensitive input; its keys are not secret and are needed
  # for for_each and for key lookups.
  certificate_keys = toset(nonsensitive(keys(var.certificates)))

  # Inputs that exist on only one of the two services. Setting one on the
  # wrong type fails the plan (precondition on the load balancer resource)
  # instead of being silently ignored.
  lb_only_inputs_set = [for name, is_set in {
    "subnet_ids"                                                       = length(var.subnet_ids) > 0
    "shape_details"                                                    = var.shape_details != null
    "ip_mode"                                                          = var.ip_mode != null
    "ipv6subnet_cidr"                                                  = var.ipv6subnet_cidr != null
    "is_delete_protection_enabled"                                     = var.is_delete_protection_enabled != null
    "is_request_id_enabled"                                            = var.is_request_id_enabled != null
    "request_id_header"                                                = var.request_id_header != null
    "hostnames"                                                        = length(var.hostnames) > 0
    "rule_sets"                                                        = length(var.rule_sets) > 0
    "routing_policies"                                                 = length(var.routing_policies) > 0
    "certificates"                                                     = length(local.certificate_keys) > 0
    "ssl_cipher_suites"                                                = length(var.ssl_cipher_suites) > 0
    "listeners[*].ssl_configuration"                                   = anytrue([for l in values(var.listeners) : l.ssl_configuration != null])
    "listeners[*].connection_configuration"                            = anytrue([for l in values(var.listeners) : l.connection_configuration != null])
    "listeners[*].hostname_keys"                                       = anytrue([for l in values(var.listeners) : length(l.hostname_keys) > 0])
    "listeners[*].rule_set_keys"                                       = anytrue([for l in values(var.listeners) : length(l.rule_set_keys) > 0])
    "listeners[*].routing_policy_key"                                  = anytrue([for l in values(var.listeners) : l.routing_policy_key != null])
    "backend_sets[*].backend_max_connections"                          = anytrue([for b in values(var.backend_sets) : b.backend_max_connections != null])
    "backend_sets[*].ssl_configuration"                                = anytrue([for b in values(var.backend_sets) : b.ssl_configuration != null])
    "backend_sets[*].lb_cookie_session_persistence_configuration"      = anytrue([for b in values(var.backend_sets) : b.lb_cookie_session_persistence_configuration != null])
    "backend_sets[*].session_persistence_configuration"                = anytrue([for b in values(var.backend_sets) : b.session_persistence_configuration != null])
    "backend_sets[*].health_checker.is_force_plain_text"               = anytrue([for b in values(var.backend_sets) : b.health_checker.is_force_plain_text != null])
    "backend_sets[*].health_checker.is_dynamic_backend_weight_enabled" = anytrue([for b in values(var.backend_sets) : b.health_checker.is_dynamic_backend_weight_enabled != null])
    "backend_sets[*].health_checker.default_weight"                    = anytrue([for b in values(var.backend_sets) : b.health_checker.default_weight != null])
    "icmp_backend_set_key"                                             = var.icmp_backend_set_key != null
    "backend_sets[*].backends[*].max_connections"                      = anytrue(flatten([for b in values(var.backend_sets) : [for be in values(b.backends) : be.max_connections != null]]))
  } : name if is_set]

  nlb_only_inputs_set = [for name, is_set in {
    "subnet_id"                                                   = var.subnet_id != null
    "nlb_ip_version"                                              = var.nlb_ip_version != null
    "assigned_private_ipv4"                                       = var.assigned_private_ipv4 != null
    "assigned_ipv6"                                               = var.assigned_ipv6 != null
    "subnet_ipv6cidr"                                             = var.subnet_ipv6cidr != null
    "is_preserve_source_destination"                              = var.is_preserve_source_destination != null
    "is_symmetric_hash_enabled"                                   = var.is_symmetric_hash_enabled != null
    "listeners[*].ip_version"                                     = anytrue([for l in values(var.listeners) : l.ip_version != null])
    "listeners[*].is_ppv2enabled"                                 = anytrue([for l in values(var.listeners) : l.is_ppv2enabled != null])
    "listeners[*].tcp_idle_timeout"                               = anytrue([for l in values(var.listeners) : l.tcp_idle_timeout != null])
    "listeners[*].udp_idle_timeout"                               = anytrue([for l in values(var.listeners) : l.udp_idle_timeout != null])
    "listeners[*].l3ip_idle_timeout"                              = anytrue([for l in values(var.listeners) : l.l3ip_idle_timeout != null])
    "backend_sets[*].ip_version"                                  = anytrue([for b in values(var.backend_sets) : b.ip_version != null])
    "backend_sets[*].is_preserve_source"                          = anytrue([for b in values(var.backend_sets) : b.is_preserve_source != null])
    "backend_sets[*].is_fail_open"                                = anytrue([for b in values(var.backend_sets) : b.is_fail_open != null])
    "backend_sets[*].is_instant_failover_enabled"                 = anytrue([for b in values(var.backend_sets) : b.is_instant_failover_enabled != null])
    "backend_sets[*].is_instant_failover_tcp_reset_enabled"       = anytrue([for b in values(var.backend_sets) : b.is_instant_failover_tcp_reset_enabled != null])
    "backend_sets[*].are_operationally_active_backends_preferred" = anytrue([for b in values(var.backend_sets) : b.are_operationally_active_backends_preferred != null])
    "backend_sets[*].health_checker.request_data"                 = anytrue([for b in values(var.backend_sets) : b.health_checker.request_data != null])
    "backend_sets[*].health_checker.response_data"                = anytrue([for b in values(var.backend_sets) : b.health_checker.response_data != null])
    "backend_sets[*].health_checker.dns"                          = anytrue([for b in values(var.backend_sets) : b.health_checker.dns != null])
    "backend_sets[*].backends[*].target_id"                       = anytrue(flatten([for b in values(var.backend_sets) : [for be in values(b.backends) : be.target_id != null]]))
  } : name if is_set]

  # Backends flattened across backend sets, keyed "<backend set>/<backend>".
  backends = merge([
    for sk, s in var.backend_sets : {
      for bk, b in s.backends : "${sk}/${bk}" => merge(b, { backend_set_key = sk })
    }
  ]...)

  # Backend sets a listener can send traffic to, directly or through its
  # routing policy.
  listener_backend_set_keys = flatten([
    for l in values(var.listeners) : [
      l.backend_set_key,
      try([for r in var.routing_policies[l.routing_policy_key].rules : r.backend_set_key], []),
    ]
  ])

  lb  = try(oci_load_balancer_load_balancer.this[0], null)
  nlb = try(oci_network_load_balancer_network_load_balancer.this[0], null)

  # Not through local.lb: its try() makes the whole object unknown when one attribute
  # is (a new NSG, for example), and callers may replace what uses an unknown ID.
  load_balancer_id = one(concat(oci_load_balancer_load_balancer.this[*].id, oci_network_load_balancer_network_load_balancer.this[*].id))
}

################################################################################
# Load Balancer (application)
################################################################################

resource "oci_load_balancer_load_balancer" "this" {
  count = local.create_lb ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = var.name
  shape          = local.lb_shape
  subnet_ids     = var.subnet_ids
  is_private     = var.is_private

  shape_details {
    minimum_bandwidth_in_mbps = local.lb_shape_details.minimum_bandwidth_in_mbps
    maximum_bandwidth_in_mbps = local.lb_shape_details.maximum_bandwidth_in_mbps
  }

  ip_mode                      = var.ip_mode
  ipv6subnet_cidr              = var.ipv6subnet_cidr
  network_security_group_ids   = var.network_security_group_ids
  is_delete_protection_enabled = var.is_delete_protection_enabled
  is_request_id_enabled        = var.is_request_id_enabled
  request_id_header            = var.request_id_header

  dynamic "reserved_ips" {
    for_each = var.reserved_ips
    content {
      id = reserved_ips.value
    }
  }

  freeform_tags = var.tags
  defined_tags  = var.defined_tags

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

  lifecycle {
    precondition {
      condition     = length(var.subnet_ids) > 0
      error_message = "load_balancer_type = \"application\" needs at least one entry in subnet_ids."
    }
    precondition {
      condition     = length(local.nlb_only_inputs_set) == 0
      error_message = "These inputs only apply to load_balancer_type = \"network\": ${join(", ", local.nlb_only_inputs_set)}."
    }
    # OCI auto-injects Oracle-Tags into defined_tags; ignoring both tag maps
    # avoids perpetual drift. Matches the sibling OCI modules.
    ignore_changes = [defined_tags, freeform_tags]
  }
}

################################################################################
# Network Load Balancer (network)
################################################################################

resource "oci_network_load_balancer_network_load_balancer" "this" {
  count = local.create_nlb ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = var.name
  subnet_id      = var.subnet_id
  is_private     = var.is_private

  nlb_ip_version                 = var.nlb_ip_version
  assigned_private_ipv4          = var.assigned_private_ipv4
  assigned_ipv6                  = var.assigned_ipv6
  subnet_ipv6cidr                = var.subnet_ipv6cidr
  network_security_group_ids     = var.network_security_group_ids
  is_preserve_source_destination = var.is_preserve_source_destination
  is_symmetric_hash_enabled      = var.is_symmetric_hash_enabled

  dynamic "reserved_ips" {
    for_each = var.reserved_ips
    content {
      id = reserved_ips.value
    }
  }

  freeform_tags = var.tags
  defined_tags  = var.defined_tags

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

  lifecycle {
    precondition {
      condition     = var.subnet_id != null
      error_message = "load_balancer_type = \"network\" needs subnet_id."
    }
    precondition {
      condition     = length(local.lb_only_inputs_set) == 0
      error_message = "These inputs only apply to load_balancer_type = \"application\": ${join(", ", local.lb_only_inputs_set)}."
    }
    ignore_changes = [defined_tags, freeform_tags]
  }
}
