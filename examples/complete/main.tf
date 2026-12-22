provider "oci" {
  region = local.region
}

locals {
  name   = "ex-complete"
  region = "us-ashburn-1"

  vcn_cidr    = "10.0.0.0/16"
  public_cidr = cidrsubnet(local.vcn_cidr, 8, 1)
  app_cidr    = cidrsubnet(local.vcn_cidr, 8, 10)

  tags = {
    Example    = local.name
    GithubRepo = "terraform-oci-load-balancer"
    GithubOrg  = "terraform-oci-modules"
  }
}

################################################################################
# Supporting resources: VCN and a reserved public IP
################################################################################

module "vcn" {
  source  = "terraform-oci-modules/vcn/oci"
  version = "~> 0.8"

  name           = local.name
  compartment_id = var.compartment_id
  vcn_cidr_block = local.vcn_cidr

  public_subnets  = [local.public_cidr]
  private_subnets = [local.app_cidr]

  enable_nat_gateway = true
  single_nat_gateway = true

  # The VCN module locks the default security list down, so open the listener
  # ports and ping on a dedicated public security list.
  public_dedicated_security_list = true
  public_inbound_security_rules = [
    {
      protocol    = "6" # TCP
      source      = "0.0.0.0/0"
      description = "Load balancer listener on 80"
      tcp_options = { min = 80, max = 80 }
    },
    {
      protocol    = "6" # TCP
      source      = "0.0.0.0/0"
      description = "Load balancer listener on 443"
      tcp_options = { min = 443, max = 443 }
    },
    {
      protocol     = "1" # ICMP
      source       = "0.0.0.0/0"
      description  = "Ping (echo request) to the load balancer"
      icmp_options = { type = 8 }
    },
  ]

  tags = local.tags
}

resource "oci_core_public_ip" "lb" {
  compartment_id = var.compartment_id
  lifetime       = "RESERVED"
  display_name   = "${local.name}-lb"

  freeform_tags = local.tags

  lifecycle {
    # OCI sets private_ip_id when it assigns the IP to the load balancer.
    ignore_changes = [private_ip_id]
  }
}

################################################################################
# Load Balancer Module
#
# HTTP redirects to HTTPS. HTTPS terminates TLS with a certificate from the OCI
# Certificates service, serves two virtual hosts, adds security headers and
# routes /api to its own backend set. Cookie stickiness on the web tier.
################################################################################

module "lb" {
  source = "../../"

  name           = local.name
  compartment_id = var.compartment_id
  subnet_ids     = module.vcn.public_subnets
  reserved_ips   = [oci_core_public_ip.lb.id]

  shape_details = {
    minimum_bandwidth_in_mbps = 10
    maximum_bandwidth_in_mbps = 100
  }

  is_request_id_enabled = true
  request_id_header     = "X-Request-Id"

  backend_sets = {
    web = {
      policy = "LEAST_CONNECTIONS"
      health_checker = {
        protocol    = "HTTP"
        port        = 8080
        url_path    = "/health"
        return_code = 200
      }
      lb_cookie_session_persistence_configuration = {
        cookie_name  = "X-Oracle-BMC-LBS-Route"
        is_secure    = true
        is_http_only = true
      }
      backends = {
        web1 = { ip_address = cidrhost(local.app_cidr, 10), port = 8080 }
        web2 = { ip_address = cidrhost(local.app_cidr, 11), port = 8080 }
      }
    }
    api = {
      policy = "ROUND_ROBIN"
      health_checker = {
        protocol = "HTTP"
        port     = 9000
        url_path = "/healthz"

        # Each backend reports its own weight in the X-Dynamic-Backend-Weight
        # header of its health check response.
        is_dynamic_backend_weight_enabled = true
        default_weight                    = 10
      }
      backends = {
        api1 = { ip_address = cidrhost(local.app_cidr, 20), port = 9000 }
      }
    }
  }

  # Answer ping only while the web tier is healthy.
  icmp_backend_set_key = "web"

  hostnames = {
    www = "www.${var.domain_name}"
    api = "api.${var.domain_name}"
  }

  rule_sets = {
    https_redirect = {
      items = [
        {
          action        = "REDIRECT"
          response_code = 301
          conditions    = [{ attribute_name = "PATH", attribute_value = "/", operator = "PREFIX_MATCH" }]
          redirect_uri  = { protocol = "HTTPS", port = 443 }
        },
      ]
    }
    security_headers = {
      items = [
        { action = "ADD_HTTP_RESPONSE_HEADER", header = "Strict-Transport-Security", value = "max-age=31536000" },
        { action = "ADD_HTTP_RESPONSE_HEADER", header = "X-Content-Type-Options", value = "nosniff" },
        { action = "REMOVE_HTTP_RESPONSE_HEADER", header = "Server" },
      ]
    }
  }

  routing_policies = {
    paths = {
      rules = [
        { name = "api", condition = "any(http.request.url.path sw (i '/api'))", backend_set_key = "api" },
        { name = "default", condition = "any(http.request.url.path sw '/')", backend_set_key = "web" },
      ]
    }
  }

  listeners = {
    http = {
      port     = 80
      protocol = "HTTP"
      # Every request is redirected. The default backend set still must not be
      # "web": OCI rejects a secure stickiness cookie on a plain HTTP listener.
      backend_set_key = "api"
      rule_set_keys   = ["https_redirect"]
    }
    https = {
      port               = 443
      protocol           = "HTTP2"
      backend_set_key    = "web"
      hostname_keys      = ["www", "api"]
      rule_set_keys      = ["security_headers"]
      routing_policy_key = "paths"
      ssl_configuration = {
        certificate_ids   = [var.certificate_id]
        cipher_suite_name = "oci-default-http2-tls-12-13-ssl-cipher-suite-v1"
        protocols         = ["TLSv1.2", "TLSv1.3"]
      }
      connection_configuration = {
        idle_timeout_in_seconds = 120
      }
    }
  }

  tags = local.tags
}
