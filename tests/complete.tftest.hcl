# Mock test for examples/complete. No real OCI resources, no credentials.
#   terraform test -filter=tests/complete.tftest.hcl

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
  compartment_id = "ocid1.compartment.oc1..aaaaaaaamockcompleteexamplecompartment0000000001"
  certificate_id = "ocid1.certificate.oc1.iad.aaaaaaaamockcertificate"
}

run "complete_example" {
  command = apply

  module {
    source = "./examples/complete"
  }

  assert {
    condition     = output.id != null
    error_message = "The load balancer must be created."
  }
  assert {
    condition     = toset(keys(output.listeners)) == toset(["http", "https"])
    error_message = "The example must create the http and https listeners."
  }
  assert {
    condition     = toset(keys(output.backend_sets)) == toset(["web", "api"]) && length(output.backend_sets["web"].backends) == 2
    error_message = "The example must create backend sets web (two backends) and api."
  }
  assert {
    condition     = toset(keys(output.hostnames)) == toset(["www", "api"]) && output.hostnames["api"].hostname == "api.example.com"
    error_message = "The example must create the www and api virtual hosts under domain_name."
  }
  assert {
    condition     = toset(keys(output.rule_sets)) == toset(["https-redirect", "security-headers"])
    error_message = "The example must create both rule sets."
  }
  assert {
    condition     = keys(output.routing_policies) == ["paths"]
    error_message = "The example must create the paths routing policy."
  }
}
