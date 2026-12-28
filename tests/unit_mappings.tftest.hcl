################################################################################
# Mock unit tests: fast, free, no real OCI resources.
#
# Exercises input->config mapping for both load balancer types (application
# and network), key resolution between maps, backend flattening, the cross-type
# guards, and tags, against the module root with a mocked OCI provider. Every
# validation block and every precondition has a matching reject case. Run on
# its own:
#   terraform test -filter=tests/unit_mappings.tftest.hcl
################################################################################

mock_provider "oci" {
  mock_resource "oci_core_network_security_group" {
    defaults = {
      id = "ocid1.networksecuritygroup.oc1.iad.aaaaaaaaunitnsg" # OpenTofu uses it in plans
    }
  }
}

variables {
  name           = "unit"
  compartment_id = "ocid1.compartment.oc1..aaaaaaaaunitcompartment"
  subnet_ids     = ["ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"]

  backend_sets = {
    web = {
      policy         = "ROUND_ROBIN"
      health_checker = { protocol = "HTTP", port = 80, url_path = "/health" }
      backends = {
        a = { ip_address = "10.0.1.10", port = 80 }
      }
    }
  }

  listeners = {
    http = { port = 80, protocol = "HTTP", backend_set_key = "web" }
  }
}

# --- application: core mapping ----------------------------------------------

run "application_is_the_default_type" {
  command = plan

  assert {
    condition     = length(oci_load_balancer_load_balancer.this) == 1 && length(oci_network_load_balancer_network_load_balancer.this) == 0
    error_message = "The default type must create one application load balancer and no network load balancer."
  }
  assert {
    condition     = oci_load_balancer_load_balancer.this[0].shape == "flexible"
    error_message = "The shape must always be flexible."
  }
  assert {
    condition     = oci_load_balancer_load_balancer.this[0].display_name == "unit"
    error_message = "name must map to display_name."
  }
  assert {
    condition = (
      oci_load_balancer_load_balancer.this[0].shape_details[0].minimum_bandwidth_in_mbps == 10 &&
      oci_load_balancer_load_balancer.this[0].shape_details[0].maximum_bandwidth_in_mbps == 10
    )
    error_message = "shape_details must default to 10 / 10 Mbps."
  }
  assert {
    condition     = oci_load_balancer_load_balancer.this[0].is_private == false
    error_message = "is_private must default to false (public), like AWS internal = false."
  }
  assert {
    condition     = output.load_balancer_type == "application"
    error_message = "load_balancer_type output must echo the type."
  }
}

run "application_children_map_by_key" {
  command = plan

  assert {
    condition     = oci_load_balancer_backend_set.this["web"].name == "web" && oci_load_balancer_backend_set.this["web"].policy == "ROUND_ROBIN"
    error_message = "The backend set map key must be the OCI name."
  }
  assert {
    condition     = oci_load_balancer_listener.this["http"].default_backend_set_name == "web"
    error_message = "backend_set_key must resolve to the backend set name."
  }
  assert {
    condition     = oci_load_balancer_backend.this["web/a"].backendset_name == "web" && oci_load_balancer_backend.this["web/a"].ip_address == "10.0.1.10"
    error_message = "Backends must be keyed <set>/<backend> and attached to their set."
  }
  assert {
    condition     = length(oci_network_load_balancer_backend_set.this) == 0 && length(oci_network_load_balancer_listener.this) == 0
    error_message = "No network resources may be created for an application load balancer."
  }
}

run "application_settings_pass_through" {
  command = plan

  variables {
    shape_details                = { minimum_bandwidth_in_mbps = 100, maximum_bandwidth_in_mbps = 500 }
    is_private                   = true
    ip_mode                      = "IPV6"
    ipv6subnet_cidr              = "2001:db8:0:1::/64"
    is_delete_protection_enabled = true
    is_request_id_enabled        = true
    request_id_header            = "X-Request-Id"
    network_security_group_ids   = ["ocid1.networksecuritygroup.oc1.iad.aaaaaaaaunitnsg"]
    reserved_ips                 = ["ocid1.publicip.oc1.iad.aaaaaaaaunitip"]
  }

  assert {
    condition     = oci_load_balancer_load_balancer.this[0].shape_details[0].maximum_bandwidth_in_mbps == 500
    error_message = "shape_details must pass through."
  }
  assert {
    condition = (
      oci_load_balancer_load_balancer.this[0].ip_mode == "IPV6" &&
      oci_load_balancer_load_balancer.this[0].ipv6subnet_cidr == "2001:db8:0:1::/64" &&
      oci_load_balancer_load_balancer.this[0].is_delete_protection_enabled == true &&
      oci_load_balancer_load_balancer.this[0].request_id_header == "X-Request-Id"
    )
    error_message = "Application settings must pass through."
  }
  assert {
    condition     = contains(oci_load_balancer_load_balancer.this[0].network_security_group_ids, "ocid1.networksecuritygroup.oc1.iad.aaaaaaaaunitnsg")
    error_message = "network_security_group_ids must pass through."
  }
  assert {
    condition     = oci_load_balancer_load_balancer.this[0].reserved_ips[0].id == "ocid1.publicip.oc1.iad.aaaaaaaaunitip"
    error_message = "reserved_ips must map to reserved_ips blocks."
  }
}

run "backend_set_details_map" {
  command = plan

  variables {
    backend_sets = {
      web = {
        policy = "LEAST_CONNECTIONS"
        health_checker = {
          protocol            = "HTTP"
          port                = 8080
          url_path            = "/ready"
          return_code         = 204
          retries             = 5
          interval_in_millis  = 15000
          timeout_in_millis   = 4000
          is_force_plain_text = true
        }
        backend_max_connections = 300
        lb_cookie_session_persistence_configuration = {
          cookie_name = "X-Oracle-BMC-LBS-Route"
          # Not secure: the default listener here is plain HTTP, and OCI
          # rejects a secure cookie behind it.
          is_secure = false
        }
        ssl_configuration = {
          trusted_certificate_authority_ids = ["ocid1.cabundle.oc1.iad.aaaaaaaaunitca"]
          verify_depth                      = 3
        }
        backends = {
          a = { ip_address = "10.0.1.10", port = 8080, weight = 3, backup = false, drain = true, offline = false, max_connections = 50 }
        }
      }
    }
  }

  assert {
    condition     = oci_load_balancer_backend_set.this["web"].health_checker[0].interval_ms == 15000
    error_message = "health_checker.interval_in_millis must map to interval_ms on the application load balancer."
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["web"].health_checker[0].is_force_plain_text == true && oci_load_balancer_backend_set.this["web"].health_checker[0].return_code == 204
    error_message = "health_checker fields must pass through."
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["web"].lb_cookie_session_persistence_configuration[0].cookie_name == "X-Oracle-BMC-LBS-Route"
    error_message = "lb_cookie_session_persistence_configuration must map."
  }
  assert {
    condition     = length(oci_load_balancer_backend_set.this["web"].session_persistence_configuration) == 0
    error_message = "Only the configured persistence block may be sent."
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["web"].ssl_configuration[0].verify_depth == 3
    error_message = "Backend ssl_configuration must map."
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["web"].ssl_configuration[0].verify_peer_certificate == true
    error_message = "Trusted CAs without verify_peer_certificate must turn verification on."
  }
  assert {
    condition     = oci_load_balancer_backend.this["web/a"].weight == 3 && oci_load_balancer_backend.this["web/a"].drain == true && oci_load_balancer_backend.this["web/a"].max_connections == 50
    error_message = "Backend fields must pass through."
  }
}

run "dynamic_backend_weights_map" {
  command = plan
  variables {
    backend_sets = { web = {
      policy         = "ROUND_ROBIN"
      health_checker = { protocol = "HTTP", port = 80, is_dynamic_backend_weight_enabled = true, default_weight = 5 }
    } }
  }
  assert {
    condition = (
      oci_load_balancer_backend_set.this["web"].health_checker[0].is_dynamic_backend_weight_enabled == true &&
      oci_load_balancer_backend_set.this["web"].health_checker[0].default_weight == 5
    )
    error_message = "Dynamic backend weight settings must map to the health checker."
  }
}

run "dynamic_backend_weights_send_oci_defaults" {
  command = plan
  variables {
    backend_sets = {
      web     = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 80 } }
      dynamic = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 90, is_dynamic_backend_weight_enabled = true } }
    }
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["web"].health_checker[0].is_dynamic_backend_weight_enabled == false
    error_message = "Unset must be sent as false, or removing the input would leave dynamic weights on."
  }
  assert {
    condition     = oci_load_balancer_backend_set.this["dynamic"].health_checker[0].default_weight == 1
    error_message = "An unset default_weight must be sent as 1 when dynamic weights are on."
  }
}

run "icmp_config_is_off_by_default" {
  command = plan
  assert {
    condition     = length(oci_load_balancer_load_balancer_icmp_config.this) == 0
    error_message = "No ICMP config may be created unless icmp_backend_set_key is set."
  }
}

run "icmp_config_maps" {
  command = plan
  variables {
    icmp_backend_set_key = "web"
  }
  assert {
    condition     = oci_load_balancer_load_balancer_icmp_config.this[0].icmp_backend_set_names == tolist(["web"])
    error_message = "icmp_backend_set_key must map to icmp_backend_set_names."
  }
}

run "icmp_config_accepts_backend_set_behind_routing_policy" {
  command = plan
  variables {
    icmp_backend_set_key = "api"
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 80 } }
      api = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 90 } }
    }
    routing_policies = { paths = { rules = [{ name = "api", condition = "any(http.request.url.path sw '/api')", backend_set_key = "api" }] } }
    listeners        = { http = { port = 80, protocol = "HTTP", backend_set_key = "web", routing_policy_key = "paths" } }
  }
  assert {
    condition     = length(oci_load_balancer_load_balancer_icmp_config.this) == 1
    error_message = "A backend set reached through a routing policy must be accepted."
  }
}

run "backends_flatten_across_sets" {
  command = plan

  variables {
    backend_sets = {
      web = {
        policy         = "ROUND_ROBIN"
        health_checker = { protocol = "TCP", port = 80 }
        backends = {
          a = { ip_address = "10.0.1.10", port = 80 }
          b = { ip_address = "10.0.1.11", port = 80 }
        }
      }
      api = {
        policy         = "IP_HASH"
        health_checker = { protocol = "TCP", port = 8080 }
        backends = {
          a = { ip_address = "10.0.2.10", port = 8080 }
        }
      }
    }
  }

  assert {
    condition     = toset(keys(oci_load_balancer_backend.this)) == toset(["web/a", "web/b", "api/a"])
    error_message = "Backends must be flattened to <set>/<backend> keys, so equal backend keys in two sets do not collide."
  }
  assert {
    condition     = oci_load_balancer_backend.this["api/a"].backendset_name == "api"
    error_message = "Each backend must attach to its own set."
  }
}

run "listener_routing_and_tls_resolve_keys" {
  command = plan

  variables {
    hostnames = {
      app = "app.example.com"
    }
    rule_sets = {
      headers = {
        items = [
          { action = "ADD_HTTP_RESPONSE_HEADER", header = "X-Frame-Options", value = "DENY" },
        ]
      }
    }
    routing_policies = {
      paths = {
        rules = [
          { name = "api", condition = "any(http.request.url.path sw (i '/api'))", backend_set_key = "web" },
        ]
      }
    }
    certificates = {
      bundle = {
        public_certificate = "-----BEGIN CERTIFICATE-----unit-----END CERTIFICATE-----"
        private_key        = "-----BEGIN PRIVATE KEY-----unit-----END PRIVATE KEY-----"
      }
    }
    ssl_cipher_suites = {
      strict = ["ECDHE-RSA-AES256-GCM-SHA384"]
    }
    listeners = {
      https = {
        port               = 443
        protocol           = "HTTP"
        backend_set_key    = "web"
        hostname_keys      = ["app"]
        rule_set_keys      = ["headers"]
        routing_policy_key = "paths"
        ssl_configuration = {
          certificate_key   = "bundle"
          cipher_suite_name = "strict"
          protocols         = ["TLSv1.2", "TLSv1.3"]
        }
        connection_configuration = {
          idle_timeout_in_seconds            = 120
          backend_tcp_proxy_protocol_version = 2
        }
      }
    }
  }

  assert {
    condition     = oci_load_balancer_listener.this["https"].hostname_names == tolist(["app"])
    error_message = "hostname_keys must resolve to hostname names."
  }
  assert {
    condition     = oci_load_balancer_listener.this["https"].rule_set_names == tolist(["headers"])
    error_message = "rule_set_keys must resolve to rule set names."
  }
  assert {
    condition     = oci_load_balancer_listener.this["https"].routing_policy_name == "paths"
    error_message = "routing_policy_key must resolve to the routing policy name."
  }
  assert {
    condition     = oci_load_balancer_listener.this["https"].ssl_configuration[0].certificate_name == "bundle"
    error_message = "certificate_key must resolve to the certificate bundle name."
  }
  assert {
    condition     = oci_load_balancer_listener.this["https"].ssl_configuration[0].verify_peer_certificate == false
    error_message = "A listener without trusted CAs must not turn on mutual TLS (the provider default is true)."
  }
  assert {
    condition     = oci_load_balancer_listener.this["https"].connection_configuration[0].idle_timeout_in_seconds == "120"
    error_message = "idle_timeout_in_seconds must be sent as the string the provider expects."
  }
  assert {
    condition     = oci_load_balancer_hostname.this["app"].hostname == "app.example.com"
    error_message = "hostnames must map name => hostname."
  }
  assert {
    condition = (
      oci_load_balancer_load_balancer_routing_policy.this["paths"].rules[0].actions[0].name == "FORWARD_TO_BACKENDSET" &&
      oci_load_balancer_load_balancer_routing_policy.this["paths"].rules[0].actions[0].backend_set_name == "web"
    )
    error_message = "Routing rules must forward to the backend set named by backend_set_key."
  }
  assert {
    condition     = oci_load_balancer_load_balancer_routing_policy.this["paths"].condition_language_version == "V1"
    error_message = "condition_language_version must default to V1."
  }
  assert {
    condition     = oci_load_balancer_ssl_cipher_suite.this["strict"].ciphers == tolist(["ECDHE-RSA-AES256-GCM-SHA384"])
    error_message = "ssl_cipher_suites must map name => ciphers."
  }
  assert {
    condition     = output.certificate_names == { bundle = "bundle" }
    error_message = "certificate_names output must list the bundle names only."
  }
}

run "tags_map_to_freeform_and_defined" {
  command = plan

  variables {
    tags         = { Team = "platform" }
    defined_tags = { "Operations.CostCenter" = "42" }
  }

  assert {
    condition     = oci_load_balancer_load_balancer.this[0].freeform_tags == tomap({ Team = "platform" })
    error_message = "tags must map to freeform_tags."
  }
  assert {
    condition     = oci_load_balancer_load_balancer.this[0].defined_tags == tomap({ "Operations.CostCenter" = "42" })
    error_message = "defined_tags must pass through."
  }
}

run "timeouts_apply_to_children" {
  command = plan

  variables {
    timeouts = { create = "45m", delete = "30m" }
  }

  assert {
    condition     = oci_load_balancer_load_balancer.this[0].timeouts.create == "45m"
    error_message = "timeouts must apply to the load balancer."
  }
  assert {
    condition     = oci_load_balancer_listener.this["http"].timeouts.delete == "30m"
    error_message = "timeouts must apply to child resources too."
  }
}

run "create_false_creates_nothing" {
  command = plan

  variables {
    create = false
  }

  assert {
    condition = (
      length(oci_load_balancer_load_balancer.this) == 0 &&
      length(oci_load_balancer_listener.this) == 0 &&
      length(oci_load_balancer_backend_set.this) == 0 &&
      length(oci_load_balancer_backend.this) == 0
    )
    error_message = "create = false must create nothing."
  }
  assert {
    condition     = output.id == null && output.load_balancer_type == null && output.listeners == {}
    error_message = "Outputs must be empty when create = false."
  }
}

# --- network: core mapping --------------------------------------------------

run "network_type_creates_only_network_resources" {
  command = plan

  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    nlb_ip_version     = "IPV4_AND_IPV6"

    is_preserve_source_destination = true
    is_symmetric_hash_enabled      = true
    assigned_private_ipv4          = "10.0.1.5"

    backend_sets = {
      tcp = {
        policy             = "FIVE_TUPLE"
        is_preserve_source = true
        is_fail_open       = true
        ip_version         = "IPV4"
        health_checker = {
          protocol           = "TCP"
          port               = 22
          interval_in_millis = 10000
          request_data       = "cGluZw=="
        }
        backends = {
          vm = { target_id = "ocid1.instance.oc1.iad.aaaaaaaaunitvm", port = 22, backup = true, drain = false, offline = false, weight = 2 }
          ip = { ip_address = "10.0.1.20", port = 22 }
        }
      }
    }
    listeners = {
      ssh = { port = 22, protocol = "TCP", backend_set_key = "tcp", tcp_idle_timeout = 600, is_ppv2enabled = true }
    }
  }

  assert {
    condition     = length(oci_network_load_balancer_network_load_balancer.this) == 1 && length(oci_load_balancer_load_balancer.this) == 0
    error_message = "network must create one network load balancer and no application load balancer."
  }
  assert {
    condition = (
      oci_network_load_balancer_network_load_balancer.this[0].subnet_id == "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet" &&
      oci_network_load_balancer_network_load_balancer.this[0].nlb_ip_version == "IPV4_AND_IPV6" &&
      oci_network_load_balancer_network_load_balancer.this[0].is_symmetric_hash_enabled == true &&
      oci_network_load_balancer_network_load_balancer.this[0].assigned_private_ipv4 == "10.0.1.5"
    )
    error_message = "Network load balancer settings must pass through."
  }
  assert {
    condition     = oci_network_load_balancer_backend_set.this["tcp"].health_checker[0].interval_in_millis == 10000
    error_message = "health_checker.interval_in_millis must map unchanged on the network load balancer."
  }
  assert {
    condition     = oci_network_load_balancer_backend_set.this["tcp"].is_fail_open == true && oci_network_load_balancer_backend_set.this["tcp"].is_preserve_source == true
    error_message = "Network backend set flags must pass through."
  }
  assert {
    condition = (
      oci_network_load_balancer_backend.this["tcp/vm"].target_id == "ocid1.instance.oc1.iad.aaaaaaaaunitvm" &&
      oci_network_load_balancer_backend.this["tcp/vm"].is_backup == true &&
      oci_network_load_balancer_backend.this["tcp/vm"].weight == 2
    )
    error_message = "backup / drain / offline must map to is_backup / is_drain / is_offline, and target_id must pass through."
  }
  assert {
    condition     = oci_network_load_balancer_listener.this["ssh"].default_backend_set_name == "tcp" && oci_network_load_balancer_listener.this["ssh"].tcp_idle_timeout == 600
    error_message = "Network listener must resolve backend_set_key and pass its settings through."
  }
  assert {
    condition     = output.load_balancer_type == "network"
    error_message = "load_balancer_type output must echo the type."
  }
}

run "network_dns_health_check_maps" {
  command = plan

  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    backend_sets = {
      dns = {
        policy = "THREE_TUPLE"
        health_checker = {
          protocol = "DNS"
          port     = 53
          dns      = { domain_name = "example.com", query_type = "A", transport_protocol = "UDP" }
        }
      }
    }
    listeners = {
      dns = { port = 53, protocol = "UDP", backend_set_key = "dns" }
    }
  }

  assert {
    condition     = oci_network_load_balancer_backend_set.this["dns"].health_checker[0].dns[0].domain_name == "example.com"
    error_message = "health_checker.dns must map."
  }
}

# --- reject cases: variable validations ---------------------------------------

run "rejects_unknown_type" {
  command = plan
  variables {
    load_balancer_type = "gateway"
  }
  expect_failures = [var.load_balancer_type]
}

run "rejects_bad_compartment_id" {
  command = plan
  variables {
    compartment_id = "not-an-ocid"
  }
  expect_failures = [var.compartment_id]
}

run "rejects_empty_name" {
  command = plan
  variables {
    name = ""
  }
  expect_failures = [var.name]
}

run "rejects_bad_subnet_ids" {
  command = plan
  variables {
    subnet_ids = ["ocid1.vcn.oc1.iad.aaaa"]
  }
  expect_failures = [var.subnet_ids]
}

run "rejects_bad_subnet_id" {
  command = plan
  variables {
    subnet_id = "ocid1.vcn.oc1.iad.aaaa"
  }
  expect_failures = [var.subnet_id]
}

run "rejects_bad_nsg_ids" {
  command = plan
  variables {
    network_security_group_ids = ["sg-123"]
  }
  expect_failures = [var.network_security_group_ids]
}

run "rejects_bad_reserved_ips" {
  command = plan
  variables {
    reserved_ips = ["eipalloc-123"]
  }
  expect_failures = [var.reserved_ips]
}

run "rejects_shape_min_above_max" {
  command = plan
  variables {
    shape_details = { minimum_bandwidth_in_mbps = 500, maximum_bandwidth_in_mbps = 100 }
  }
  expect_failures = [var.shape_details]
}

run "rejects_shape_above_8000" {
  command = plan
  variables {
    shape_details = { minimum_bandwidth_in_mbps = 10, maximum_bandwidth_in_mbps = 9000 }
  }
  expect_failures = [var.shape_details]
}

run "rejects_bad_ip_mode" {
  command = plan
  variables {
    ip_mode = "DUALSTACK"
  }
  expect_failures = [var.ip_mode]
}

run "rejects_request_id_header_without_x_prefix" {
  command = plan
  variables {
    request_id_header = "Request-Id"
  }
  expect_failures = [var.request_id_header]
}

run "rejects_bad_nlb_ip_version" {
  command = plan
  variables {
    nlb_ip_version = "DUALSTACK"
  }
  expect_failures = [var.nlb_ip_version]
}

run "rejects_bad_backend_set_key" {
  command = plan
  variables {
    backend_sets = {
      "web set" = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" } }
    }
    listeners = {}
  }
  expect_failures = [var.backend_sets]
}

run "rejects_bad_backend_key" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, backends = { "a/b" = { ip_address = "10.0.1.10", port = 80 } } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_unknown_policy" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "WEIGHTED", health_checker = { protocol = "TCP" } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_unknown_health_check_protocol" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "ICMP" } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_both_persistence_blocks" {
  command = plan
  variables {
    backend_sets = {
      web = {
        policy                                      = "ROUND_ROBIN"
        health_checker                              = { protocol = "TCP" }
        lb_cookie_session_persistence_configuration = {}
        session_persistence_configuration           = { cookie_name = "JSESSIONID" }
      }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_without_address" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, backends = { a = { port = 80 } } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_port_out_of_range" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, backends = { a = { ip_address = "10.0.1.10", port = 70000 } } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_ssl_with_both_certificate_sources" {
  command = plan
  variables {
    backend_sets = {
      web = {
        policy            = "ROUND_ROBIN"
        health_checker    = { protocol = "TCP" }
        ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa"], certificate_key = "bundle" }
      }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_ssl_with_two_certificate_ids" {
  command = plan
  variables {
    backend_sets = {
      web = {
        policy            = "ROUND_ROBIN"
        health_checker    = { protocol = "TCP" }
        ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa", "ocid1.certificate.oc1.iad.bbbb"] }
      }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_ssl_unknown_protocol" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, ssl_configuration = { protocols = ["SSLv3"] } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_ssl_bad_server_order_preference" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, ssl_configuration = { server_order_preference = "ON" } }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_backend_set_bad_ip_version" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" }, ip_version = "IPV5" }
    }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_bad_listener_key" {
  command = plan
  variables {
    listeners = {
      "http listener" = { port = 80, protocol = "HTTP", backend_set_key = "web" }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_port_out_of_range" {
  command = plan
  variables {
    listeners = {
      http = { port = 65536, protocol = "HTTP", backend_set_key = "web" }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_https_listener_protocol" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTPS", backend_set_key = "web" }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_ssl_without_certificate" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { cipher_suite_name = "oci-default-ssl-cipher-suite-v1" } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_ssl_with_two_certificate_ids" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa", "ocid1.certificate.oc1.iad.bbbb"] } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_ssl_unknown_protocol" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa"], protocols = ["TLSv1.4"] } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_ssl_bad_server_order_preference" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa"], server_order_preference = "YES" } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_bad_proxy_protocol_version" {
  command = plan
  variables {
    listeners = {
      tcp = { port = 443, protocol = "TCP", backend_set_key = "web", connection_configuration = { idle_timeout_in_seconds = 60, backend_tcp_proxy_protocol_version = 3 } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_bad_proxy_protocol_option" {
  command = plan
  variables {
    listeners = {
      tcp = { port = 443, protocol = "TCP", backend_set_key = "web", connection_configuration = { idle_timeout_in_seconds = 60, backend_tcp_proxy_protocol_options = ["PP2_TYPE_SSL"] } }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_listener_bad_ip_version" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "web", ip_version = "IPV5" }
    }
  }
  expect_failures = [var.listeners]
}

run "rejects_bad_hostname_key" {
  command = plan
  variables {
    hostnames = { "app.example" = "app.example.com" }
  }
  expect_failures = [var.hostnames]
}

run "rejects_bad_rule_set_key" {
  command = plan
  variables {
    rule_sets = { "edge rules" = { items = [{ action = "ALLOW" }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_dash_in_rule_set_key" {
  # Live-verified 2026-12-13: OCI requires ^[a-zA-Z_][a-zA-Z_0-9]*$ for rule set names.
  command = plan
  variables {
    rule_sets = { https-redirect = { items = [{ action = "ALLOW" }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_rule_set_key_starting_with_a_digit" {
  command = plan
  variables {
    rule_sets = { "1edge" = { items = [{ action = "ALLOW" }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_empty_rule_set" {
  command = plan
  variables {
    rule_sets = { edge = { items = [] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_unknown_rule_action" {
  command = plan
  variables {
    rule_sets = { edge = { items = [{ action = "FIXED_RESPONSE" }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_unknown_rule_condition_attribute" {
  command = plan
  variables {
    rule_sets = { edge = { items = [{ action = "ALLOW", conditions = [{ attribute_name = "HOST_HEADER", attribute_value = "x" }] }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_unknown_rule_condition_operator" {
  command = plan
  variables {
    rule_sets = { edge = { items = [{ action = "REDIRECT", conditions = [{ attribute_name = "PATH", attribute_value = "/", operator = "REGEX_MATCH" }] }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_bad_redirect_response_code" {
  command = plan
  variables {
    rule_sets = { edge = { items = [{ action = "REDIRECT", response_code = 304 }] } }
  }
  expect_failures = [var.rule_sets]
}

run "rejects_bad_routing_policy_key" {
  command = plan
  variables {
    routing_policies = { "my paths" = { rules = [{ name = "r", condition = "x", backend_set_key = "web" }] } }
  }
  expect_failures = [var.routing_policies]
}

run "rejects_dash_in_routing_policy_key" {
  command = plan
  variables {
    routing_policies = { api-paths = { rules = [{ name = "r", condition = "x", backend_set_key = "web" }] } }
  }
  expect_failures = [var.routing_policies]
}

run "rejects_dash_in_routing_rule_name" {
  command = plan
  variables {
    routing_policies = { paths = { rules = [{ name = "api-rule", condition = "x", backend_set_key = "web" }] } }
  }
  expect_failures = [var.routing_policies]
}

run "allows_dash_in_listener_and_hostname_keys" {
  # Live-verified 2026-12-13: OCI accepts dashes in listener and hostname names.
  command = plan
  variables {
    hostnames = { app-host = "app.example.com" }
    listeners = { http-alt = { port = 8080, protocol = "HTTP", backend_set_key = "web", hostname_keys = ["app-host"] } }
  }
  assert {
    condition     = oci_load_balancer_listener.this["http-alt"].hostname_names == tolist(["app-host"])
    error_message = "Dashes must stay allowed in listener and hostname names."
  }
}

run "rejects_secure_cookie_behind_plain_http_listener" {
  # Live-verified 2026-12-13: OCI 400 "Backend set web with secure cookie flag
  # enabled is associated with a non HTTPS or a non gRPC listener".
  command = plan
  variables {
    backend_sets = {
      web = {
        policy                                      = "ROUND_ROBIN"
        health_checker                              = { protocol = "HTTP", port = 80, url_path = "/health" }
        lb_cookie_session_persistence_configuration = { is_secure = true }
      }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "allows_secure_cookie_behind_https_listener" {
  command = plan
  variables {
    backend_sets = {
      web = {
        policy                                      = "ROUND_ROBIN"
        health_checker                              = { protocol = "HTTP", port = 80, url_path = "/health" }
        lb_cookie_session_persistence_configuration = { is_secure = true }
      }
    }
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { certificate_ids = ["ocid1.certificate.oc1.iad.aaaa"] } }
    }
  }
  assert {
    condition     = length(oci_load_balancer_listener.this) == 1
    error_message = "A secure cookie behind an HTTPS listener must be allowed."
  }
}

run "rejects_unknown_condition_language_version" {
  command = plan
  variables {
    routing_policies = { paths = { condition_language_version = "V2", rules = [{ name = "r", condition = "x", backend_set_key = "web" }] } }
  }
  expect_failures = [var.routing_policies]
}

run "rejects_empty_routing_policy" {
  command = plan
  variables {
    routing_policies = { paths = { rules = [] } }
  }
  expect_failures = [var.routing_policies]
}

run "rejects_duplicate_routing_rule_names" {
  command = plan
  variables {
    routing_policies = {
      paths = {
        rules = [
          { name = "r", condition = "x", backend_set_key = "web" },
          { name = "r", condition = "y", backend_set_key = "web" },
        ]
      }
    }
  }
  expect_failures = [var.routing_policies]
}

run "rejects_bad_certificate_key" {
  command = plan
  variables {
    certificates = { "my cert" = { public_certificate = "x" } }
  }
  expect_failures = [var.certificates]
}

run "rejects_bad_cipher_suite_key" {
  command = plan
  variables {
    ssl_cipher_suites = { "my suite" = ["ECDHE-RSA-AES256-GCM-SHA384"] }
  }
  expect_failures = [var.ssl_cipher_suites]
}

run "rejects_empty_cipher_suite" {
  command = plan
  variables {
    ssl_cipher_suites = { strict = [] }
  }
  expect_failures = [var.ssl_cipher_suites]
}

# --- reject cases: preconditions ----------------------------------------------

run "rejects_application_without_subnet_ids" {
  command = plan
  variables {
    subnet_ids = []
  }
  expect_failures = [oci_load_balancer_load_balancer.this]
}

run "rejects_network_input_on_application" {
  command = plan
  variables {
    is_symmetric_hash_enabled = true
  }
  expect_failures = [oci_load_balancer_load_balancer.this]
}

run "rejects_network_listener_field_on_application" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "web", tcp_idle_timeout = 300 }
    }
  }
  expect_failures = [oci_load_balancer_load_balancer.this]
}

run "rejects_network_without_subnet_id" {
  command = plan
  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    backend_sets       = { tcp = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" } } }
    listeners          = { tcp = { port = 80, protocol = "TCP", backend_set_key = "tcp" } }
  }
  expect_failures = [oci_network_load_balancer_network_load_balancer.this]
}

run "rejects_application_input_on_network" {
  command = plan
  variables {
    load_balancer_type = "network"
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    backend_sets       = { tcp = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" } } }
    listeners          = { tcp = { port = 80, protocol = "TCP", backend_set_key = "tcp" } }
  }
  # subnet_ids is still set from the file-level variables: an application-only input.
  expect_failures = [oci_network_load_balancer_network_load_balancer.this]
}

run "rejects_network_protocol_on_application_listener" {
  command = plan
  variables {
    listeners = {
      dns = { port = 53, protocol = "UDP", backend_set_key = "web" }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_application_protocol_on_network_listener" {
  command = plan
  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    backend_sets       = { tcp = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" } } }
    listeners          = { http = { port = 80, protocol = "HTTP2", backend_set_key = "tcp" } }
  }
  expect_failures = [oci_network_load_balancer_listener.this]
}

run "rejects_network_policy_on_application_backend_set" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" } }
    }
  }
  expect_failures = [oci_load_balancer_backend_set.this]
}

run "rejects_network_health_check_protocol_on_application" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "UDP" } }
    }
  }
  expect_failures = [oci_load_balancer_backend_set.this]
}

run "rejects_application_policy_on_network_backend_set" {
  command = plan
  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    backend_sets       = { tcp = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" } } }
    listeners          = { tcp = { port = 80, protocol = "TCP", backend_set_key = "tcp" } }
  }
  expect_failures = [oci_network_load_balancer_backend_set.this]
}

run "rejects_target_id_backend_on_application" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, backends = { vm = { target_id = "ocid1.instance.oc1.iad.aaaa", port = 80 } } }
    }
  }
  # target_id is a network-only input.
  expect_failures = [oci_load_balancer_load_balancer.this]
}

run "rejects_unknown_backend_set_key_on_application_listener" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "missing" }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_unknown_backend_set_key_on_network_listener" {
  command = plan
  variables {
    load_balancer_type = "network"
    subnet_ids         = []
    subnet_id          = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    backend_sets       = { tcp = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP" } } }
    listeners          = { tcp = { port = 80, protocol = "TCP", backend_set_key = "missing" } }
  }
  expect_failures = [oci_network_load_balancer_listener.this]
}

run "rejects_unknown_hostname_key" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "web", hostname_keys = ["missing"] }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_unknown_rule_set_key" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "web", rule_set_keys = ["missing"] }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_unknown_routing_policy_key" {
  command = plan
  variables {
    listeners = {
      http = { port = 80, protocol = "HTTP", backend_set_key = "web", routing_policy_key = "missing" }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_unknown_certificate_key_on_listener" {
  command = plan
  variables {
    listeners = {
      https = { port = 443, protocol = "HTTP", backend_set_key = "web", ssl_configuration = { certificate_key = "missing" } }
    }
  }
  expect_failures = [oci_load_balancer_listener.this]
}

run "rejects_unknown_certificate_key_on_backend_set" {
  command = plan
  variables {
    backend_sets = {
      web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP" }, ssl_configuration = { certificate_key = "missing" } }
    }
  }
  expect_failures = [oci_load_balancer_backend_set.this]
}

run "rejects_unknown_backend_set_key_in_routing_policy" {
  command = plan
  variables {
    routing_policies = { paths = { rules = [{ name = "r", condition = "x", backend_set_key = "missing" }] } }
  }
  expect_failures = [oci_load_balancer_load_balancer_routing_policy.this]
}

run "rejects_dynamic_weight_on_tcp_health_check" {
  command = plan
  variables {
    backend_sets = { web = { policy = "ROUND_ROBIN", health_checker = { protocol = "TCP", port = 80, is_dynamic_backend_weight_enabled = true } } }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_default_weight_without_dynamic_weights" {
  command = plan
  variables {
    backend_sets = { web = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 80, default_weight = 5 } } }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_default_weight_out_of_range" {
  command = plan
  variables {
    backend_sets = { web = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 80, is_dynamic_backend_weight_enabled = true, default_weight = 101 } } }
  }
  expect_failures = [var.backend_sets]
}

run "rejects_icmp_backend_set_no_listener_reaches" {
  command = plan
  variables {
    icmp_backend_set_key = "idle"
    backend_sets = {
      web  = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 80 } }
      idle = { policy = "ROUND_ROBIN", health_checker = { protocol = "HTTP", port = 90 } }
    }
  }
  expect_failures = [oci_load_balancer_load_balancer_icmp_config.this]
}

run "rejects_icmp_config_on_network" {
  command = plan
  variables {
    load_balancer_type   = "network"
    subnet_ids           = []
    subnet_id            = "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"
    icmp_backend_set_key = "web"
    backend_sets         = { web = { policy = "FIVE_TUPLE", health_checker = { protocol = "TCP", port = 80 } } }
    listeners            = { tcp = { port = 80, protocol = "TCP", backend_set_key = "web" } }
  }
  expect_failures = [oci_network_load_balancer_network_load_balancer.this]
}

# --- mock apply (kept last: it leaves objects in the shared test state) ------

# The items block is a set; its members are only fully known after apply.
run "rule_set_items_map" {
  command = apply

  variables {
    rule_sets = {
      edge = {
        items = [
          {
            action        = "REDIRECT"
            response_code = 301
            conditions    = [{ attribute_name = "PATH", attribute_value = "/old", operator = "PREFIX_MATCH" }]
            redirect_uri  = { protocol = "HTTPS", port = 443, host = "{host}", path = "/new", query = "{query}" }
          },
          {
            action          = "CONTROL_ACCESS_USING_HTTP_METHODS"
            allowed_methods = ["GET", "HEAD"]
            status_code     = 405
          },
          {
            action                  = "IP_BASED_MAX_CONNECTIONS"
            default_max_connections = 100
            ip_max_connections      = [{ ip_addresses = ["10.0.0.0/8"], max_connections = 500 }]
          },
        ]
      }
    }
  }

  assert {
    condition     = length(oci_load_balancer_rule_set.this["edge"].items) == 3
    error_message = "Every rule set item must be sent."
  }
  assert {
    condition = anytrue([
      for i in oci_load_balancer_rule_set.this["edge"].items :
      i.action == "REDIRECT" && i.response_code == 301 && try(i.redirect_uri[0].path, null) == "/new" && try(i.conditions[0].operator, null) == "PREFIX_MATCH"
    ])
    error_message = "A REDIRECT item must carry its response code, redirect_uri and conditions."
  }
  assert {
    condition = anytrue([
      for i in oci_load_balancer_rule_set.this["edge"].items :
      i.action == "IP_BASED_MAX_CONNECTIONS" && try(i.ip_max_connections[0].max_connections, null) == 500
    ])
    error_message = "ip_max_connections must map."
  }
}

# --- The id output survives an NSG created in the same apply -------------------
# Each check cannot be evaluated, and fails, when the ID is unknown.

run "application_before_new_nsg" {
  command = apply

  module {
    source = "./tests/fixtures/new-nsg"
  }

  variables {
    load_balancer_type = "application"
    attach_new_nsg     = false
  }
}

run "application_id_stays_known_with_new_nsg" {
  command = plan

  module {
    source = "./tests/fixtures/new-nsg"
  }

  variables {
    load_balancer_type = "application"
    attach_new_nsg     = true
  }

  assert {
    condition     = output.id != ""
    error_message = "The load balancer ID must stay known when an NSG is added."
  }
}

run "network_before_new_nsg" {
  command = apply

  module {
    source = "./tests/fixtures/new-nsg"
  }

  variables {
    load_balancer_type = "network"
    attach_new_nsg     = false
  }
}

run "network_id_stays_known_with_new_nsg" {
  command = plan

  module {
    source = "./tests/fixtures/new-nsg"
  }

  variables {
    load_balancer_type = "network"
    attach_new_nsg     = true
  }

  assert {
    condition     = output.id != ""
    error_message = "The load balancer ID must stay known when an NSG is added."
  }
}
