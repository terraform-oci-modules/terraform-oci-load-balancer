################################################################################
# Core / Control
################################################################################

variable "create" {
  description = "Controls if resources should be created (master switch - affects all resources)"
  type        = bool
  default     = true
}

variable "load_balancer_type" {
  description = <<-EOT
    Which OCI service to use. `application` creates a flexible Load Balancer
    (`oci_load_balancer_*`, layer 7 plus TCP proxying). `network` creates a
    Network Load Balancer (`oci_network_load_balancer_*`, layer 3/4
    pass-through). Inputs that only exist on the other type are rejected at
    plan time.
  EOT
  type        = string
  default     = "application"

  validation {
    condition     = contains(["application", "network"], var.load_balancer_type)
    error_message = "load_balancer_type must be application or network."
  }
}

variable "name" {
  description = "Display name of the load balancer. Mutable and not required to be unique"
  type        = string

  validation {
    condition     = length(var.name) > 0 && length(var.name) <= 255
    error_message = "name must be 1-255 characters."
  }
}

variable "compartment_id" {
  description = "The OCID of the compartment to create the load balancer in"
  type        = string

  validation {
    condition     = can(regex("^ocid1\\.(compartment|tenancy)\\.[a-z0-9.]+", var.compartment_id))
    error_message = "compartment_id must be a valid OCID starting with ocid1.compartment or ocid1.tenancy."
  }
}

variable "tags" {
  description = "A map of freeform tags to add to the load balancer. Applied at create time only (changes are ignored, matching the sibling OCI modules)"
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "defined_tags" {
  description = "A map of defined tags (namespace.key = value) to add to the load balancer. Applied at create time only (changes are ignored, matching the sibling OCI modules)"
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "timeouts" {
  description = "Create / update / delete timeout overrides, applied to the load balancer and to every child resource (listeners, backend sets, backends, ...)"
  type = object({
    create = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null
}

################################################################################
# Placement and networking
################################################################################

variable "subnet_ids" {
  description = "`application` only. Subnet OCIDs to place the load balancer in (at least one; a regional subnet is the usual choice)"
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for s in var.subnet_ids : can(regex("^ocid1\\.subnet\\.", s))])
    error_message = "Each subnet_ids entry must be a subnet OCID starting with ocid1.subnet."
  }
}

variable "subnet_id" {
  description = "`network` only. The subnet OCID to place the network load balancer in"
  type        = string
  default     = null

  validation {
    condition     = var.subnet_id == null ? true : can(regex("^ocid1\\.subnet\\.", var.subnet_id))
    error_message = "subnet_id must be a subnet OCID starting with ocid1.subnet."
  }
}

variable "is_private" {
  description = "Whether the load balancer gets only a VCN-local (private) IP address. The inverse of the AWS `internal` flag, with the same default (public)"
  type        = bool
  default     = false
  nullable    = false
}

variable "network_security_group_ids" {
  description = "OCIDs of existing network security groups to attach. The module never creates NSGs"
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for s in var.network_security_group_ids : can(regex("^ocid1\\.networksecuritygroup\\.", s))])
    error_message = "Each network_security_group_ids entry must be an NSG OCID starting with ocid1.networksecuritygroup."
  }
}

variable "reserved_ips" {
  description = "OCIDs of reserved public IPs to assign to a public load balancer, instead of an ephemeral IP"
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for s in var.reserved_ips : can(regex("^ocid1\\.publicip\\.", s))])
    error_message = "Each reserved_ips entry must be a public IP OCID starting with ocid1.publicip."
  }
}

################################################################################
# Application load balancer only
################################################################################

variable "shape_details" {
  description = "`application` only. Bandwidth of the `flexible` shape in Mbps. The minimum is pre-provisioned; the maximum is a ceiling. Defaults to 10 / 10 when unset"
  type = object({
    minimum_bandwidth_in_mbps = number
    maximum_bandwidth_in_mbps = number
  })
  default = null

  validation {
    condition = var.shape_details == null ? true : (
      var.shape_details.minimum_bandwidth_in_mbps >= 10 &&
      var.shape_details.maximum_bandwidth_in_mbps <= 8000 &&
      var.shape_details.minimum_bandwidth_in_mbps <= var.shape_details.maximum_bandwidth_in_mbps
    )
    error_message = "shape_details must satisfy 10 <= minimum_bandwidth_in_mbps <= maximum_bandwidth_in_mbps <= 8000."
  }
}

variable "ip_mode" {
  description = "`application` only. IP version of the load balancer: IPV4 or IPV6 (dual stack)"
  type        = string
  default     = null

  validation {
    condition     = var.ip_mode == null ? true : contains(["IPV4", "IPV6"], var.ip_mode)
    error_message = "ip_mode must be IPV4 or IPV6."
  }
}

variable "ipv6subnet_cidr" {
  description = "`application` only. The IPv6 CIDR of the subnet to take the load balancer's IPv6 address from"
  type        = string
  default     = null
}

variable "is_delete_protection_enabled" {
  description = "`application` only. When true, OCI refuses to delete the load balancer until this is turned off. The AWS `enable_deletion_protection` analog"
  type        = bool
  default     = null
}

variable "is_request_id_enabled" {
  description = "`application` only. Whether HTTP listeners add a request ID header to each request"
  type        = bool
  default     = null
}

variable "request_id_header" {
  description = "`application` only. Name of the request ID header. Must start with `X-`"
  type        = string
  default     = null

  validation {
    condition     = var.request_id_header == null ? true : can(regex("^X-", var.request_id_header))
    error_message = "request_id_header must start with X-."
  }
}

################################################################################
# Network load balancer only
################################################################################

variable "nlb_ip_version" {
  description = "`network` only. IP version of the network load balancer: IPV4, IPV4_AND_IPV6 or IPV6"
  type        = string
  default     = null

  validation {
    condition     = var.nlb_ip_version == null ? true : contains(["IPV4", "IPV4_AND_IPV6", "IPV6"], var.nlb_ip_version)
    error_message = "nlb_ip_version must be IPV4, IPV4_AND_IPV6 or IPV6."
  }
}

variable "assigned_private_ipv4" {
  description = "`network` only. A fixed private IPv4 address from the subnet for the network load balancer"
  type        = string
  default     = null
}

variable "assigned_ipv6" {
  description = "`network` only. A fixed IPv6 address from the subnet for the network load balancer"
  type        = string
  default     = null
}

variable "subnet_ipv6cidr" {
  description = "`network` only. The IPv6 CIDR of the subnet to take the network load balancer's IPv6 address from"
  type        = string
  default     = null
}

variable "is_preserve_source_destination" {
  description = "`network` only. When true, the network load balancer keeps the client source and destination addresses in the packets it forwards"
  type        = bool
  default     = null
}

variable "is_symmetric_hash_enabled" {
  description = "`network` only. Enables symmetric hashing (requires is_preserve_source_destination)"
  type        = bool
  default     = null
}

################################################################################
# Backend sets (target groups)
################################################################################

variable "backend_sets" {
  description = <<-EOT
    Map of backend sets, keyed by name (the OCI backend set name, which cannot
    be changed). The AWS target group analog.

    Per entry (both types unless marked):
      policy         : LB: ROUND_ROBIN | LEAST_CONNECTIONS | IP_HASH.
                       NLB: TWO_TUPLE | THREE_TUPLE | FIVE_TUPLE.
      health_checker : required. protocol (LB: HTTP | TCP; NLB: HTTP | HTTPS |
                       TCP | UDP | DNS), port, url_path, return_code,
                       response_body_regex, retries, interval_in_millis,
                       timeout_in_millis.
                       LB only: is_force_plain_text,
                       is_dynamic_backend_weight_enabled (HTTP checks only: the
                       backend sets its own weight, 0-100, in the
                       X-Dynamic-Backend-Weight header of its health check
                       response) and default_weight (1-100, used when that
                       header is missing or invalid; OCI defaults to 1).
                       NLB only: request_data, response_data, dns.
      backends       : map of backends. The key is a Terraform key only; OCI
                       names a backend after its address and port.
                         ip_address : required for LB.
                         target_id  : NLB only, an instance OCID (instead of
                                      or as well as ip_address).
                         port, weight, backup, drain, offline.
                         max_connections : LB only.
      LB only: backend_max_connections, ssl_configuration (TLS to the
               backends; verify_peer_certificate defaults to true only
               when trusted_certificate_authority_ids is set),
               lb_cookie_session_persistence_configuration or
               session_persistence_configuration (not both).
      NLB only: ip_version, is_preserve_source, is_fail_open,
                is_instant_failover_enabled,
                is_instant_failover_tcp_reset_enabled,
                are_operationally_active_backends_preferred.
  EOT
  type = map(object({
    policy = string
    health_checker = object({
      protocol            = string
      port                = optional(number)
      url_path            = optional(string)
      return_code         = optional(number)
      response_body_regex = optional(string)
      retries             = optional(number)
      interval_in_millis  = optional(number)
      timeout_in_millis   = optional(number)
      is_force_plain_text = optional(bool)
      request_data        = optional(string)
      response_data       = optional(string)

      is_dynamic_backend_weight_enabled = optional(bool)
      default_weight                    = optional(number)

      dns = optional(object({
        domain_name        = string
        query_class        = optional(string)
        query_type         = optional(string)
        rcodes             = optional(list(string))
        transport_protocol = optional(string)
      }))
    })

    backends = optional(map(object({
      ip_address      = optional(string)
      target_id       = optional(string)
      port            = number
      weight          = optional(number)
      backup          = optional(bool)
      drain           = optional(bool)
      offline         = optional(bool)
      max_connections = optional(number)
    })), {})

    backend_max_connections = optional(number)
    lb_cookie_session_persistence_configuration = optional(object({
      cookie_name        = optional(string)
      disable_fallback   = optional(bool)
      domain             = optional(string)
      is_http_only       = optional(bool)
      is_secure          = optional(bool)
      max_age_in_seconds = optional(number)
      path               = optional(string)
    }))
    session_persistence_configuration = optional(object({
      cookie_name      = string
      disable_fallback = optional(bool)
    }))
    ssl_configuration = optional(object({
      certificate_ids                   = optional(list(string))
      certificate_key                   = optional(string)
      cipher_suite_name                 = optional(string)
      protocols                         = optional(list(string))
      server_order_preference           = optional(string)
      trusted_certificate_authority_ids = optional(list(string))
      verify_depth                      = optional(number)
      verify_peer_certificate           = optional(bool)
    }))

    ip_version                                  = optional(string)
    is_preserve_source                          = optional(bool)
    is_fail_open                                = optional(bool)
    is_instant_failover_enabled                 = optional(bool)
    is_instant_failover_tcp_reset_enabled       = optional(bool)
    are_operationally_active_backends_preferred = optional(bool)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.backend_sets : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "Each backend set name (map key) must be letters, digits, dash or underscore."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.backend_sets : [for bk, b in v.backends : can(regex("^[A-Za-z0-9_-]+$", bk))]
    ]))
    error_message = "Each backend key in backend_sets[*].backends must be letters, digits, dash or underscore."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      contains(["ROUND_ROBIN", "LEAST_CONNECTIONS", "IP_HASH", "TWO_TUPLE", "THREE_TUPLE", "FIVE_TUPLE"], v.policy)
    ])
    error_message = "backend_sets[*].policy must be ROUND_ROBIN, LEAST_CONNECTIONS or IP_HASH (application) or TWO_TUPLE, THREE_TUPLE or FIVE_TUPLE (network)."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets : contains(["HTTP", "HTTPS", "TCP", "UDP", "DNS"], v.health_checker.protocol)
    ])
    error_message = "backend_sets[*].health_checker.protocol must be HTTP or TCP (application) or HTTP, HTTPS, TCP, UDP or DNS (network)."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      !coalesce(v.health_checker.is_dynamic_backend_weight_enabled, false) || v.health_checker.protocol == "HTTP"
    ])
    error_message = "backend_sets[*].health_checker.is_dynamic_backend_weight_enabled needs protocol = \"HTTP\" (OCI accepts it on TCP checks but ignores it)."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      v.health_checker.default_weight == null || coalesce(v.health_checker.is_dynamic_backend_weight_enabled, false)
    ])
    error_message = "backend_sets[*].health_checker.default_weight needs is_dynamic_backend_weight_enabled = true."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      coalesce(v.health_checker.default_weight, 1) >= 1 && coalesce(v.health_checker.default_weight, 1) <= 100
    ])
    error_message = "backend_sets[*].health_checker.default_weight must be 1-100."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      !(v.lb_cookie_session_persistence_configuration != null && v.session_persistence_configuration != null)
    ])
    error_message = "backend_sets[*] cannot set both lb_cookie_session_persistence_configuration and session_persistence_configuration."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.backend_sets : [for bk, b in v.backends : b.ip_address != null || b.target_id != null]
    ]))
    error_message = "Each backend_sets[*].backends entry needs an ip_address (or, for network, a target_id)."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.backend_sets : [for bk, b in v.backends : b.port >= 0 && b.port <= 65535]
    ]))
    error_message = "backend_sets[*].backends[*].port must be 0-65535."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      v.ssl_configuration == null ? true : !(v.ssl_configuration.certificate_ids != null && v.ssl_configuration.certificate_key != null)
    ])
    error_message = "backend_sets[*].ssl_configuration cannot set both certificate_ids and certificate_key."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      v.ssl_configuration == null ? true : length(coalesce(v.ssl_configuration.certificate_ids, [])) <= 1
    ])
    error_message = "backend_sets[*].ssl_configuration.certificate_ids takes at most one OCID (an OCI API limit)."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      v.ssl_configuration == null ? true : alltrue([for p in coalesce(v.ssl_configuration.protocols, []) : contains(["TLSv1", "TLSv1.1", "TLSv1.2", "TLSv1.3"], p)])
    ])
    error_message = "backend_sets[*].ssl_configuration.protocols entries must be TLSv1, TLSv1.1, TLSv1.2 or TLSv1.3."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets :
      v.ssl_configuration == null ? true : (v.ssl_configuration.server_order_preference == null || contains(["ENABLED", "DISABLED"], coalesce(v.ssl_configuration.server_order_preference, "ENABLED")))
    ])
    error_message = "backend_sets[*].ssl_configuration.server_order_preference must be ENABLED or DISABLED."
  }
  validation {
    condition = alltrue([
      for k, v in var.backend_sets : v.ip_version == null || contains(["IPV4", "IPV6"], coalesce(v.ip_version, "IPV4"))
    ])
    error_message = "backend_sets[*].ip_version must be IPV4 or IPV6."
  }
}

variable "icmp_backend_set_key" {
  description = "`application` only. Key in `backend_sets` whose health decides whether the load balancer answers ping. A listener must be able to reach it (`backend_set_key` or its routing policy). Leave null for the OCI default, where ping does not depend on backend health"
  type        = string
  default     = null
}

################################################################################
# Listeners
################################################################################

variable "listeners" {
  description = <<-EOT
    Map of listeners, keyed by name (the OCI listener name, which cannot be
    changed).

    Per entry (both types unless marked):
      port            : listener port (0 is allowed on network for ANY / L3IP).
      protocol        : LB: HTTP | HTTP2 | TCP | GRPC | HTTP3.
                        NLB: ANY | TCP | UDP | TCP_AND_UDP | L3IP.
                        There is no HTTPS protocol on OCI: use HTTP (or HTTP2)
                        plus ssl_configuration.
      backend_set_key : key in var.backend_sets for the default action.
      LB only:
        ssl_configuration        : terminate TLS. Set exactly one of
                                   certificate_ids (one OCI Certificates
                                   service OCID) or certificate_key (a key in
                                   var.certificates). Also cipher_suite_name
                                   (a predefined suite or a key in
                                   var.ssl_cipher_suites), protocols,
                                   server_order_preference,
                                   has_session_resumption, mutual TLS via
                                   verify_peer_certificate / verify_depth /
                                   trusted_certificate_authority_ids.
                                   verify_peer_certificate defaults to true
                                   only when trusted CAs are given (the
                                   provider's own default is always true).
        connection_configuration : idle_timeout_in_seconds,
                                   backend_tcp_proxy_protocol_version (1 or 2),
                                   backend_tcp_proxy_protocol_options.
        hostname_keys            : keys in var.hostnames (virtual hosts / SNI).
        rule_set_keys            : keys in var.rule_sets.
        routing_policy_key       : key in var.routing_policies.
      NLB only: ip_version, is_ppv2enabled, tcp_idle_timeout,
                udp_idle_timeout, l3ip_idle_timeout.
  EOT
  type = map(object({
    port            = number
    protocol        = string
    backend_set_key = string

    ssl_configuration = optional(object({
      certificate_ids                   = optional(list(string))
      certificate_key                   = optional(string)
      cipher_suite_name                 = optional(string)
      protocols                         = optional(list(string))
      server_order_preference           = optional(string)
      has_session_resumption            = optional(bool)
      trusted_certificate_authority_ids = optional(list(string))
      verify_depth                      = optional(number)
      verify_peer_certificate           = optional(bool)
    }))
    connection_configuration = optional(object({
      idle_timeout_in_seconds            = number
      backend_tcp_proxy_protocol_version = optional(number)
      backend_tcp_proxy_protocol_options = optional(list(string))
    }))
    hostname_keys      = optional(list(string), [])
    rule_set_keys      = optional(list(string), [])
    routing_policy_key = optional(string)

    ip_version        = optional(string)
    is_ppv2enabled    = optional(bool)
    tcp_idle_timeout  = optional(number)
    udp_idle_timeout  = optional(number)
    l3ip_idle_timeout = optional(number)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.listeners : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "Each listener name (map key) must be letters, digits, dash or underscore."
  }
  validation {
    condition     = alltrue([for k, v in var.listeners : v.port >= 0 && v.port <= 65535])
    error_message = "listeners[*].port must be 0-65535."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      contains(["HTTP", "HTTP2", "TCP", "GRPC", "HTTP3", "ANY", "UDP", "TCP_AND_UDP", "L3IP"], v.protocol)
    ])
    error_message = "listeners[*].protocol must be HTTP, HTTP2, TCP, GRPC or HTTP3 (application) or ANY, TCP, UDP, TCP_AND_UDP or L3IP (network). For HTTPS use HTTP plus ssl_configuration."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.ssl_configuration == null ? true : ((v.ssl_configuration.certificate_ids != null) != (v.ssl_configuration.certificate_key != null))
    ])
    error_message = "listeners[*].ssl_configuration must set exactly one of certificate_ids or certificate_key."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.ssl_configuration == null ? true : length(coalesce(v.ssl_configuration.certificate_ids, [])) <= 1
    ])
    error_message = "listeners[*].ssl_configuration.certificate_ids takes at most one OCID (an OCI API limit). For several certificates on one port, use one listener per certificate with its own hostname_keys."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.ssl_configuration == null ? true : alltrue([for p in coalesce(v.ssl_configuration.protocols, []) : contains(["TLSv1", "TLSv1.1", "TLSv1.2", "TLSv1.3"], p)])
    ])
    error_message = "listeners[*].ssl_configuration.protocols entries must be TLSv1, TLSv1.1, TLSv1.2 or TLSv1.3."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.ssl_configuration == null ? true : (v.ssl_configuration.server_order_preference == null || contains(["ENABLED", "DISABLED"], coalesce(v.ssl_configuration.server_order_preference, "ENABLED")))
    ])
    error_message = "listeners[*].ssl_configuration.server_order_preference must be ENABLED or DISABLED."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.connection_configuration == null ? true : (v.connection_configuration.backend_tcp_proxy_protocol_version == null || contains([1, 2], coalesce(v.connection_configuration.backend_tcp_proxy_protocol_version, 1)))
    ])
    error_message = "listeners[*].connection_configuration.backend_tcp_proxy_protocol_version must be 1 or 2."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners :
      v.connection_configuration == null ? true : alltrue([for o in coalesce(v.connection_configuration.backend_tcp_proxy_protocol_options, []) : o == "PP2_TYPE_AUTHORITY"])
    ])
    error_message = "listeners[*].connection_configuration.backend_tcp_proxy_protocol_options entries must be PP2_TYPE_AUTHORITY."
  }
  validation {
    condition = alltrue([
      for k, v in var.listeners : v.ip_version == null || contains(["IPV4", "IPV6"], coalesce(v.ip_version, "IPV4"))
    ])
    error_message = "listeners[*].ip_version must be IPV4 or IPV6."
  }
}

################################################################################
# Routing (application only)
################################################################################

variable "hostnames" {
  description = "`application` only. Map of virtual hostnames, name => hostname (for example `app = \"app.example.com\"`). Attach to listeners with `listeners[*].hostname_keys`"
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k, v in var.hostnames : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "Each hostname name (map key) must be letters, digits, dash or underscore."
  }
}

variable "rule_sets" {
  description = <<-EOT
    `application` only. Map of rule sets, keyed by name. Attach to listeners with
    `listeners[*].rule_set_keys`. OCI allows only letters, digits and
    underscores in a rule set name (no dashes), not starting with a digit.

    Per entry, `items` is a list of rules. Each item sets `action`, one of
    ADD_HTTP_REQUEST_HEADER, EXTEND_HTTP_REQUEST_HEADER_VALUE,
    REMOVE_HTTP_REQUEST_HEADER, ADD_HTTP_RESPONSE_HEADER,
    EXTEND_HTTP_RESPONSE_HEADER_VALUE, REMOVE_HTTP_RESPONSE_HEADER, ALLOW,
    CONTROL_ACCESS_USING_HTTP_METHODS, REDIRECT, HTTP_HEADER,
    IP_BASED_MAX_CONNECTIONS, plus the fields that action uses:
      header, value, prefix, suffix         : header actions.
      allowed_methods, status_code          : CONTROL_ACCESS_USING_HTTP_METHODS.
      redirect_uri, response_code           : REDIRECT (301, 302, 303, 307, 308).
      conditions                            : ALLOW / REDIRECT. attribute_name is
                                              PATH, SOURCE_IP_ADDRESS,
                                              SOURCE_VCN_ID or
                                              SOURCE_VCN_IP_ADDRESS; operator
                                              (PATH only) is EXACT_MATCH,
                                              FORCE_LONGEST_PREFIX_MATCH,
                                              PREFIX_MATCH or SUFFIX_MATCH.
      are_invalid_characters_allowed,
      http_large_header_size_in_kb          : HTTP_HEADER.
      default_max_connections,
      ip_max_connections                    : IP_BASED_MAX_CONNECTIONS.
      description                           : free text.
  EOT
  type = map(object({
    items = list(object({
      action                         = string
      description                    = optional(string)
      header                         = optional(string)
      value                          = optional(string)
      prefix                         = optional(string)
      suffix                         = optional(string)
      allowed_methods                = optional(list(string))
      status_code                    = optional(number)
      response_code                  = optional(number)
      are_invalid_characters_allowed = optional(bool)
      http_large_header_size_in_kb   = optional(number)
      default_max_connections        = optional(number)
      conditions = optional(list(object({
        attribute_name  = string
        attribute_value = string
        operator        = optional(string)
      })), [])
      ip_max_connections = optional(list(object({
        ip_addresses    = list(string)
        max_connections = number
      })), [])
      redirect_uri = optional(object({
        host     = optional(string)
        path     = optional(string)
        port     = optional(number)
        protocol = optional(string)
        query    = optional(string)
      }))
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.rule_sets : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k))])
    error_message = "Each rule set name (map key) must be letters, digits or underscore, not starting with a digit (OCI rejects dashes here)."
  }
  validation {
    condition     = alltrue([for k, v in var.rule_sets : length(v.items) > 0])
    error_message = "rule_sets[*].items must not be empty."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.rule_sets : [
        for i in v.items : contains([
          "ADD_HTTP_REQUEST_HEADER", "EXTEND_HTTP_REQUEST_HEADER_VALUE", "REMOVE_HTTP_REQUEST_HEADER",
          "ADD_HTTP_RESPONSE_HEADER", "EXTEND_HTTP_RESPONSE_HEADER_VALUE", "REMOVE_HTTP_RESPONSE_HEADER",
          "ALLOW", "CONTROL_ACCESS_USING_HTTP_METHODS", "REDIRECT", "HTTP_HEADER", "IP_BASED_MAX_CONNECTIONS",
        ], i.action)
      ]
    ]))
    error_message = "rule_sets[*].items[*].action must be one of the OCI rule actions listed in the variable description."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.rule_sets : [
        for i in v.items : [
          for c in i.conditions : contains(["PATH", "SOURCE_IP_ADDRESS", "SOURCE_VCN_ID", "SOURCE_VCN_IP_ADDRESS"], c.attribute_name)
        ]
      ]
    ]))
    error_message = "rule_sets[*].items[*].conditions[*].attribute_name must be PATH, SOURCE_IP_ADDRESS, SOURCE_VCN_ID or SOURCE_VCN_IP_ADDRESS."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.rule_sets : [
        for i in v.items : [
          for c in i.conditions : c.operator == null || contains(["EXACT_MATCH", "FORCE_LONGEST_PREFIX_MATCH", "PREFIX_MATCH", "SUFFIX_MATCH"], coalesce(c.operator, "EXACT_MATCH"))
        ]
      ]
    ]))
    error_message = "rule_sets[*].items[*].conditions[*].operator must be EXACT_MATCH, FORCE_LONGEST_PREFIX_MATCH, PREFIX_MATCH or SUFFIX_MATCH."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.rule_sets : [
        for i in v.items : i.response_code == null || contains([301, 302, 303, 307, 308], coalesce(i.response_code, 302))
      ]
    ]))
    error_message = "rule_sets[*].items[*].response_code must be 301, 302, 303, 307 or 308."
  }
}

variable "routing_policies" {
  description = <<-EOT
    `application` only. Map of routing policies, keyed by name. Attach to a
    listener with `listeners[*].routing_policy_key`. The AWS listener rule
    conditions analog. OCI allows only letters, digits and underscores in
    policy and rule names (no dashes), not starting with a digit.

    Per entry:
      condition_language_version : V1 (the only version; the default).
      rules : ordered list (order is priority). Each rule has a `name`, a
              `condition` expression (passed through as written, for example
              `any(http.request.url.path sw (i '/api'))`) and a
              `backend_set_key` to forward matching requests to.
  EOT
  type = map(object({
    condition_language_version = optional(string, "V1")
    rules = list(object({
      name            = string
      condition       = string
      backend_set_key = string
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, v in var.routing_policies : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k))])
    error_message = "Each routing policy name (map key) must be letters, digits or underscore, not starting with a digit (OCI rejects dashes here)."
  }
  validation {
    condition = alltrue(flatten([
      for k, v in var.routing_policies : [for r in v.rules : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", r.name))]
    ]))
    error_message = "routing_policies[*].rules[*].name must be letters, digits or underscore, not starting with a digit (OCI rejects dashes here)."
  }
  validation {
    condition     = alltrue([for k, v in var.routing_policies : v.condition_language_version == "V1"])
    error_message = "routing_policies[*].condition_language_version must be V1."
  }
  validation {
    condition     = alltrue([for k, v in var.routing_policies : length(v.rules) > 0])
    error_message = "routing_policies[*].rules must not be empty."
  }
  validation {
    condition     = alltrue([for k, v in var.routing_policies : length(distinct([for r in v.rules : r.name])) == length(v.rules)])
    error_message = "routing_policies[*].rules[*].name must be unique within a routing policy."
  }
}

################################################################################
# Certificates (application only)
################################################################################

variable "certificates" {
  description = <<-EOT
    `application` only. Map of certificate bundles to upload to the load
    balancer, keyed by name. Reference one from a listener or backend set with
    `ssl_configuration.certificate_key`. Per entry: public_certificate,
    private_key, ca_certificate, passphrase (all PEM strings, all optional).

    The whole input is sensitive and is redacted in plan output, but the
    private key and passphrase are still stored in Terraform state: the OCI
    provider has no write-only argument for them. Prefer a certificate from
    the OCI Certificates service (`ssl_configuration.certificate_ids`), which
    keeps key material out of state.
  EOT
  type = map(object({
    public_certificate = optional(string)
    private_key        = optional(string)
    ca_certificate     = optional(string)
    passphrase         = optional(string)
  }))
  default   = {}
  nullable  = false
  sensitive = true

  validation {
    condition     = alltrue([for k, v in var.certificates : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "Each certificate name (map key) must be letters, digits, dash or underscore."
  }
}

variable "ssl_cipher_suites" {
  description = "`application` only. Map of custom SSL cipher suites, name => list of cipher names. Reference one with `ssl_configuration.cipher_suite_name`"
  type        = map(list(string))
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k, v in var.ssl_cipher_suites : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "Each cipher suite name (map key) must be letters, digits, dash or underscore."
  }
  validation {
    condition     = alltrue([for k, v in var.ssl_cipher_suites : length(v) > 0])
    error_message = "ssl_cipher_suites entries must list at least one cipher."
  }
}
