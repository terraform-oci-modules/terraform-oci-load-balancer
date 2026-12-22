################################################################################
# Backend sets and backends (application)
################################################################################

resource "oci_load_balancer_backend_set" "this" {
  for_each = local.create_lb ? var.backend_sets : {}

  load_balancer_id        = oci_load_balancer_load_balancer.this[0].id
  name                    = each.key
  policy                  = each.value.policy
  backend_max_connections = each.value.backend_max_connections

  health_checker {
    protocol            = each.value.health_checker.protocol
    port                = each.value.health_checker.port
    url_path            = each.value.health_checker.url_path
    return_code         = each.value.health_checker.return_code
    response_body_regex = each.value.health_checker.response_body_regex
    retries             = each.value.health_checker.retries
    interval_ms         = each.value.health_checker.interval_in_millis
    timeout_in_millis   = each.value.health_checker.timeout_in_millis
    is_force_plain_text = each.value.health_checker.is_force_plain_text

    # Send OCI's defaults (false, 1) instead of null: the provider keeps the old
    # value of an unset argument, so removing these inputs would change nothing.
    is_dynamic_backend_weight_enabled = coalesce(each.value.health_checker.is_dynamic_backend_weight_enabled, false)
    default_weight                    = coalesce(each.value.health_checker.is_dynamic_backend_weight_enabled, false) ? coalesce(each.value.health_checker.default_weight, 1) : null
  }

  dynamic "lb_cookie_session_persistence_configuration" {
    for_each = each.value.lb_cookie_session_persistence_configuration != null ? [each.value.lb_cookie_session_persistence_configuration] : []
    content {
      cookie_name        = lb_cookie_session_persistence_configuration.value.cookie_name
      disable_fallback   = lb_cookie_session_persistence_configuration.value.disable_fallback
      domain             = lb_cookie_session_persistence_configuration.value.domain
      is_http_only       = lb_cookie_session_persistence_configuration.value.is_http_only
      is_secure          = lb_cookie_session_persistence_configuration.value.is_secure
      max_age_in_seconds = lb_cookie_session_persistence_configuration.value.max_age_in_seconds
      path               = lb_cookie_session_persistence_configuration.value.path
    }
  }

  dynamic "session_persistence_configuration" {
    for_each = each.value.session_persistence_configuration != null ? [each.value.session_persistence_configuration] : []
    content {
      cookie_name      = session_persistence_configuration.value.cookie_name
      disable_fallback = session_persistence_configuration.value.disable_fallback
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
      condition     = contains(["ROUND_ROBIN", "LEAST_CONNECTIONS", "IP_HASH"], each.value.policy)
      error_message = "backend_sets[\"${each.key}\"].policy must be ROUND_ROBIN, LEAST_CONNECTIONS or IP_HASH for an application load balancer."
    }
    precondition {
      condition     = contains(["HTTP", "TCP"], each.value.health_checker.protocol)
      error_message = "backend_sets[\"${each.key}\"].health_checker.protocol must be HTTP or TCP for an application load balancer."
    }
    precondition {
      condition     = try(each.value.ssl_configuration.certificate_key, null) == null || contains(local.certificate_keys, coalesce(try(each.value.ssl_configuration.certificate_key, null), "-"))
      error_message = "backend_sets[\"${each.key}\"].ssl_configuration.certificate_key is not a key in var.certificates."
    }
  }
}

resource "oci_load_balancer_backend" "this" {
  for_each = local.create_lb ? local.backends : {}

  load_balancer_id = oci_load_balancer_load_balancer.this[0].id
  backendset_name  = oci_load_balancer_backend_set.this[each.value.backend_set_key].name
  ip_address       = each.value.ip_address
  port             = each.value.port
  weight           = each.value.weight
  backup           = each.value.backup
  drain            = each.value.drain
  offline          = each.value.offline
  max_connections  = each.value.max_connections

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

}

################################################################################
# Ping response based on backend set health (application)
################################################################################

resource "oci_load_balancer_load_balancer_icmp_config" "this" {
  count = local.create_lb && var.icmp_backend_set_key != null ? 1 : 0

  load_balancer_id       = oci_load_balancer_load_balancer.this[0].id
  icmp_backend_set_names = [var.icmp_backend_set_key]

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

  # OCI rejects a backend set that no listener reaches, so the listeners (and
  # through them the backend sets and routing policies) must exist first.
  depends_on = [oci_load_balancer_listener.this]

  lifecycle {
    precondition {
      condition     = contains(local.listener_backend_set_keys, var.icmp_backend_set_key)
      error_message = "icmp_backend_set_key must be a backend set that a listener uses, through backend_set_key or its routing policy."
    }
  }
}

################################################################################
# Backend sets and backends (network)
################################################################################

resource "oci_network_load_balancer_backend_set" "this" {
  for_each = local.create_nlb ? var.backend_sets : {}

  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.this[0].id
  name                     = each.key
  policy                   = each.value.policy
  ip_version               = each.value.ip_version
  is_preserve_source       = each.value.is_preserve_source
  is_fail_open             = each.value.is_fail_open

  is_instant_failover_enabled                 = each.value.is_instant_failover_enabled
  is_instant_failover_tcp_reset_enabled       = each.value.is_instant_failover_tcp_reset_enabled
  are_operationally_active_backends_preferred = each.value.are_operationally_active_backends_preferred

  health_checker {
    protocol            = each.value.health_checker.protocol
    port                = each.value.health_checker.port
    url_path            = each.value.health_checker.url_path
    return_code         = each.value.health_checker.return_code
    response_body_regex = each.value.health_checker.response_body_regex
    retries             = each.value.health_checker.retries
    interval_in_millis  = each.value.health_checker.interval_in_millis
    timeout_in_millis   = each.value.health_checker.timeout_in_millis
    request_data        = each.value.health_checker.request_data
    response_data       = each.value.health_checker.response_data

    dynamic "dns" {
      for_each = each.value.health_checker.dns != null ? [each.value.health_checker.dns] : []
      content {
        domain_name        = dns.value.domain_name
        query_class        = dns.value.query_class
        query_type         = dns.value.query_type
        rcodes             = dns.value.rcodes
        transport_protocol = dns.value.transport_protocol
      }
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

  lifecycle {
    precondition {
      condition     = contains(["TWO_TUPLE", "THREE_TUPLE", "FIVE_TUPLE"], each.value.policy)
      error_message = "backend_sets[\"${each.key}\"].policy must be TWO_TUPLE, THREE_TUPLE or FIVE_TUPLE for a network load balancer."
    }
  }
}

resource "oci_network_load_balancer_backend" "this" {
  for_each = local.create_nlb ? local.backends : {}

  network_load_balancer_id = oci_network_load_balancer_network_load_balancer.this[0].id
  backend_set_name         = oci_network_load_balancer_backend_set.this[each.value.backend_set_key].name
  ip_address               = each.value.ip_address
  target_id                = each.value.target_id
  port                     = each.value.port
  weight                   = each.value.weight
  is_backup                = each.value.backup
  is_drain                 = each.value.drain
  is_offline               = each.value.offline

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }
}
