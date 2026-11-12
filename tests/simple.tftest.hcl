# Mock test for examples/simple. No real OCI resources, no credentials.
#   terraform test -filter=tests/simple.tftest.hcl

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
  compartment_id = "ocid1.compartment.oc1..aaaaaaaamocksimpleexamplecompartment0000000001"
}

run "simple_example" {
  command = apply

  module {
    source = "./examples/simple"
  }

  assert {
    condition     = output.id != null
    error_message = "The load balancer must be created."
  }
  assert {
    condition     = keys(output.listeners) == ["http"] && output.listeners["http"].port == 80
    error_message = "The example must create one HTTP listener on port 80."
  }
  assert {
    condition     = output.backend_sets["web"].policy == "ROUND_ROBIN" && keys(output.backend_sets["web"].backends) == ["web1"]
    error_message = "The example must create backend set web with backend web1."
  }
  assert {
    condition     = output.backend_sets["web"].backends["web1"].ip_address == "10.0.1.10"
    error_message = "The backend must sit at host 10 of the public subnet."
  }
}
