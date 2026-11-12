################################################################################
# Hostnames (application)
################################################################################

resource "oci_load_balancer_hostname" "this" {
  for_each = local.create_lb ? var.hostnames : {}

  load_balancer_id = oci_load_balancer_load_balancer.this[0].id
  name             = each.key
  hostname         = each.value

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
# Rule sets (application)
################################################################################

resource "oci_load_balancer_rule_set" "this" {
  for_each = local.create_lb ? var.rule_sets : {}

  load_balancer_id = oci_load_balancer_load_balancer.this[0].id
  name             = each.key

  dynamic "items" {
    for_each = each.value.items
    content {
      action                         = items.value.action
      description                    = items.value.description
      header                         = items.value.header
      value                          = items.value.value
      prefix                         = items.value.prefix
      suffix                         = items.value.suffix
      allowed_methods                = items.value.allowed_methods
      status_code                    = items.value.status_code
      response_code                  = items.value.response_code
      are_invalid_characters_allowed = items.value.are_invalid_characters_allowed
      http_large_header_size_in_kb   = items.value.http_large_header_size_in_kb
      default_max_connections        = items.value.default_max_connections

      dynamic "conditions" {
        for_each = items.value.conditions
        content {
          attribute_name  = conditions.value.attribute_name
          attribute_value = conditions.value.attribute_value
          operator        = conditions.value.operator
        }
      }

      dynamic "ip_max_connections" {
        for_each = items.value.ip_max_connections
        content {
          ip_addresses    = ip_max_connections.value.ip_addresses
          max_connections = ip_max_connections.value.max_connections
        }
      }

      dynamic "redirect_uri" {
        for_each = items.value.redirect_uri != null ? [items.value.redirect_uri] : []
        content {
          host     = redirect_uri.value.host
          path     = redirect_uri.value.path
          port     = redirect_uri.value.port
          protocol = redirect_uri.value.protocol
          query    = redirect_uri.value.query
        }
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
}

################################################################################
# Routing policies (application)
################################################################################

resource "oci_load_balancer_load_balancer_routing_policy" "this" {
  for_each = local.create_lb ? var.routing_policies : {}

  load_balancer_id           = oci_load_balancer_load_balancer.this[0].id
  name                       = each.key
  condition_language_version = each.value.condition_language_version

  dynamic "rules" {
    for_each = each.value.rules
    content {
      name      = rules.value.name
      condition = rules.value.condition

      # FORWARD_TO_BACKENDSET is the only routing action the API defines.
      actions {
        name             = "FORWARD_TO_BACKENDSET"
        backend_set_name = oci_load_balancer_backend_set.this[rules.value.backend_set_key].name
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
      condition     = alltrue([for r in each.value.rules : contains(keys(var.backend_sets), r.backend_set_key)])
      error_message = "routing_policies[\"${each.key}\"].rules[*].backend_set_key must all be keys in var.backend_sets."
    }
  }
}
