terraform {
  required_version = ">= 1.7"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 9.16.0" # oci_load_balancer_load_balancer_icmp_config
    }
  }
}
