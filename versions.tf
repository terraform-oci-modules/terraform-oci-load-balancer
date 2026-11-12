terraform {
  required_version = ">= 1.7"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 7.7.0" # oci_load_balancer_load_balancer.ipv6subnet_cidr
    }
  }
}
