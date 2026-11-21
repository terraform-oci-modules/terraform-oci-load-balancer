provider "oci" {
  region = local.region
}

locals {
  name   = "ex-network"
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
      description = "Load balancer listener on 443"
      tcp_options = { min = 443, max = 443 }
    },
  ]

  tags = local.tags
}

################################################################################
# Load Balancer Module
#
# A public network load balancer (layer 4 pass-through) with one TCP listener
# and two IP backends. Backends can also be instances by OCID: set target_id
# instead of ip_address.
################################################################################

module "nlb" {
  source = "../../"

  load_balancer_type = "network"

  name           = local.name
  compartment_id = var.compartment_id
  subnet_id      = module.vcn.public_subnets[0]

  backend_sets = {
    tcp = {
      policy = "FIVE_TUPLE"
      health_checker = {
        protocol = "TCP"
        port     = 443
      }
      backends = {
        app1 = { ip_address = cidrhost(local.public_cidr, 10), port = 443 }
        app2 = { ip_address = cidrhost(local.public_cidr, 11), port = 443 }
      }
    }
  }

  listeners = {
    tcp = {
      port             = 443
      protocol         = "TCP"
      backend_set_key  = "tcp"
      tcp_idle_timeout = 300
    }
  }

  tags = local.tags
}
