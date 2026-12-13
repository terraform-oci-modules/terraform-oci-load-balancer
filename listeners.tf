################################################################################
# Listeners (application)
################################################################################

resource "oci_load_balancer_listener" "this" {
  for_each = local.create_lb ? var.listeners : {}

  load_balancer_id         = oci_load_balancer_load_balancer.this[0].id
  name                     = each.key
  port                     = each.value.port
  protocol                 = each.value.protocol
  default_backend_set_name = oci_load_balancer_backend_set.this[each.value.backend_set_key].name

  hostname_names      = [for k in each.value.hostname_keys : oci_load_balancer_hostname.this[k].name]
  rule_set_names      = [for k in each.value.rule_set_keys : oci_load_balancer_rule_set.this[k].name]
  routing_policy_name = each.value.routing_policy_key != null ? oci_load_balancer_load_balancer_routing_policy.this[each.value.routing_policy_key].name : null

  dynamic "connection_configuration" {
    for_each = each.value.connection_configuration != null ? [each.value.connection_configuration] : []
    content {
      # The provider types this as a string; the API takes a number.
      idle_timeout_in_seconds            = tostring(connection_configuration.value.idle_timeout_in_seconds)
      backend_tcp_proxy_protocol_version = connection_configuration.value.backend_tcp_proxy_protocol_version
      backend_tcp_proxy_protocol_options = connection_configuration.value.backend_tcp_proxy_protocol_options
    }
  }

  dynamic "ssl_configuration" {
    for_each = each.value.ssl_configuration != null ? [each.value.ssl_configuration] : []
    content {
      certificate_ids                   = ssl_configuration.value.certificate_ids
      certificate_name                  = ssl_configuration.value.certificate_key != null ? oci_load_balancer_certificate.this[ssl_configuration.value.certificate_key].certificate_name : null
      cipher_suite_name                 = ssl_configuration.value.cipher_suite_name
      protocols                         = ssl_configuration.value.protocols
      server_order_preference           = ssl_configuration.value.server_order_preference
      has_session_resumption            = ssl_configuration.value.has_session_resumption
      trusted_certificate_authority_ids = ssl_configuration.value.trusted_certificate_authority_ids
      verify_depth                      = ssl_configuration.value.verify_depth
      # The provider defaults this to true (mutual TLS on a listener, backend
      # certificate checks on a backend set), which OCI rejects without a CA.
      # Verify only when asked: explicitly, or by passing trusted CAs.
      verify_peer_certificate = coalesce(ssl_configuration.value.verify_peer_certificate, length(coalesce(ssl_configuration.value.trusted_certificate_authority_ids, [])) > 0)
    }
  }

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

  # cipher_suite_name may name a custom suite created by this module.
  depends_on = [oci_load_balancer_ssl_cipher_suite.this]

  lifecycle {
    precondition {
      condition     = contains(["HTTP", "HTTP2", "TCP", "GRPC", "HTTP3"], each.value.protocol)
      error_message = "listeners[\"${each.key}\"].protocol must be HTTP, HTTP2, TCP, GRPC or HTTP3 for an application load balancer."
    }
    precondition {
      condition     = contains(keys(var.backend_sets), each.value.backend_set_key)
      error_message = "listeners[\"${each.key}\"].backend_set_key \"${each.value.backend_set_key}\" is not a key in var.backend_sets."
    }
    precondition {
      # OCI: "Backend set ... with secure cookie flag enabled is associated with
      # a non HTTPS or a non gRPC listener". Every operand is null-safe because
      # Terraform 1.7 does not short-circuit ||.
      condition     = each.value.ssl_configuration != null || each.value.protocol == "GRPC" || !coalesce(try(var.backend_sets[each.value.backend_set_key].lb_cookie_session_persistence_configuration.is_secure, null), false)
      error_message = "listeners[\"${each.key}\"] has no ssl_configuration, but its backend set \"${each.value.backend_set_key}\" sets lb_cookie_session_persistence_configuration.is_secure = true. OCI only allows a secure cookie behind an HTTPS or gRPC listener."
    }
    precondition {
      condition     = alltrue([for k in each.value.hostname_keys : contains(keys(var.hostnames), k)])
      error_message = "listeners[\"${each.key}\"].hostname_keys must all be keys in var.hostnames."
    }
    precondition {
      condition     = alltrue([for k in each.value.rule_set_keys : contains(keys(var.rule_sets), k)])
      error_message = "listeners[\"${each.key}\"].rule_set_keys must all be keys in var.rule_sets."
    }
    precondition {
      condition     = each.value.routing_policy_key == null || contains(keys(var.routing_policies), coalesce(each.value.routing_policy_key, "-"))
      error_message = "listeners[\"${each.key}\"].routing_policy_key is not a key in var.routing_policies."
    }
    precondition {
      condition     = try(each.value.ssl_configuration.certificate_key, null) == null || contains(local.certificate_keys, coalesce(try(each.value.ssl_configuration.certificate_key, null), "-"))
      error_message = "listeners[\"${each.key}\"].ssl_configuration.certificate_key is not a key in var.certificates."
    }
  }
}

################################################################################
# Listeners (network)
################################################################################

resource "oci_network_load_balancer_listener" "this" {
  for_each = local.create_nlb ? var.listeners : {}

  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.this[0].id
  name                     = each.key
  port                     = each.value.port
  protocol                 = each.value.protocol
  default_backend_set_name = oci_network_load_balancer_backend_set.this[each.value.backend_set_key].name

  ip_version        = each.value.ip_version
  is_ppv2enabled    = each.value.is_ppv2enabled
  tcp_idle_timeout  = each.value.tcp_idle_timeout
  udp_idle_timeout  = each.value.udp_idle_timeout
  l3ip_idle_timeout = each.value.l3ip_idle_timeout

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
      condition     = contains(["ANY", "TCP", "UDP", "TCP_AND_UDP", "L3IP"], each.value.protocol)
      error_message = "listeners[\"${each.key}\"].protocol must be ANY, TCP, UDP, TCP_AND_UDP or L3IP for a network load balancer."
    }
    precondition {
      condition     = contains(keys(var.backend_sets), each.value.backend_set_key)
      error_message = "listeners[\"${each.key}\"].backend_set_key \"${each.value.backend_set_key}\" is not a key in var.backend_sets."
    }
  }
}
