# Mock test for examples/tls-inline. No real OCI resources, no credentials.
# The hashicorp/tls provider runs for real (local only, nothing leaves the host).
#   terraform test -filter=tests/tls-inline.tftest.hcl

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
  compartment_id = "ocid1.compartment.oc1..aaaaaaaamocktlsinlineexamplecompartment0000000001"
}

run "tls_inline_example" {
  command = apply

  module {
    source = "./examples/tls-inline"
  }

  assert {
    condition     = output.certificate_names == { self-signed = "self-signed" }
    error_message = "The example must upload one certificate bundle named self-signed."
  }
  assert {
    condition     = output.listeners["https"].port == 443
    error_message = "The example must create an HTTPS listener on 443."
  }
}
