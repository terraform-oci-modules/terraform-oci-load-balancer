# Test fixture: attaches an NSG created in the same apply, so its ID is unknown
# during the plan. Used by tests/unit_mappings.tftest.hcl with a mocked provider.

resource "oci_core_network_security_group" "this" {
  count = var.attach_new_nsg ? 1 : 0

  compartment_id = "ocid1.compartment.oc1..aaaaaaaaunitcompartment"
  vcn_id         = "ocid1.vcn.oc1.iad.aaaaaaaaunitvcn"
}

module "load_balancer" {
  source = "../../../"

  name               = "unit"
  compartment_id     = "ocid1.compartment.oc1..aaaaaaaaunitcompartment"
  load_balancer_type = var.load_balancer_type
  subnet_ids         = var.load_balancer_type == "application" ? ["ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet"] : []
  subnet_id          = var.load_balancer_type == "network" ? "ocid1.subnet.oc1.iad.aaaaaaaaunitsubnet" : null

  network_security_group_ids = oci_core_network_security_group.this[*].id
}
