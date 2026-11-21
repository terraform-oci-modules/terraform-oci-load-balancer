provider "oci" {
  region = local.region
}

locals {
  name   = "ex-simple"
  region = "us-ashburn-1"

  vcn_cidr    = "10.0.0.0/16"
  public_cidr = cidrsubnet(local.vcn_cidr, 8, 1)

  tags = {
    Example    = local.name
    GithubRepo = "terraform-oci-load-balancer"
    GithubOrg  = "terraform-oci-modules"
  }
}

################################################################################
# VCN (supporting resource)
################################################################################

module "vcn" {
  source  = "terraform-oci-modules/vcn/oci"
  version = "~> 0.8"

  name           = local.name
  compartment_id = var.compartment_id
  vcn_cidr_block = local.vcn_cidr

  public_subnets = [local.public_cidr]

  # The VCN module locks the default security list down, so open the listener
  # port on a dedicated public security list.
  public_dedicated_security_list = true
  public_inbound_security_rules = [
    {
      protocol    = "6" # TCP
      source      = "0.0.0.0/0"
      description = "Load balancer listener on 80"
      tcp_options = { min = 80, max = 80 }
    },
  ]

  tags = local.tags
}

################################################################################
# Load Balancer Module
#
# A public flexible load balancer with one HTTP listener and one backend. The
# backend IP need not exist: OCI creates it and reports it unhealthy.
################################################################################

module "lb" {
  source = "../../"

  name           = local.name
  compartment_id = var.compartment_id
  subnet_ids     = module.vcn.public_subnets

  backend_sets = {
    web = {
      policy = "ROUND_ROBIN"
      health_checker = {
        protocol = "HTTP"
        port     = 80
        url_path = "/"
      }
      backends = {
        web1 = { ip_address = cidrhost(local.public_cidr, 10), port = 80 }
      }
    }
  }

  listeners = {
    http = {
      port            = 80
      protocol        = "HTTP"
      backend_set_key = "web"
    }
  }

  tags = local.tags
}
