# Mock test for examples/network. No real OCI resources, no credentials.
#   terraform test -filter=tests/network.tftest.hcl

mock_provider "oci" {
  mock_resource "oci_core_subnet" {
    defaults = {
      id = "ocid1.subnet.oc1.iad.aaaaaaaamocksubnet"
    }
  }
  mock_resource "oci_core_public_ip" {
    defaults = {
      id = "ocid1.publicip.oc1.iad.aaaaaaaamockpublicip"
    }
  }
}

variables {
  compartment_id = "ocid1.compartment.oc1..aaaaaaaamocknetworkexamplecompartment0000000001"
}

run "network_example" {
  command = apply

  module {
    source = "./examples/network"
  }

  assert {
    condition     = output.id != null
    error_message = "The network load balancer must be created."
  }
  assert {
    condition     = output.listeners["tcp"].protocol == "TCP" && output.listeners["tcp"].default_backend_set_name == "tcp"
    error_message = "The example must create a TCP listener forwarding to backend set tcp."
  }
  assert {
    condition     = output.backend_sets["tcp"].policy == "FIVE_TUPLE" && length(output.backend_sets["tcp"].backends) == 2
    error_message = "The example must create a FIVE_TUPLE backend set with two backends."
  }
}
