################################################################################
# Certificate bundles (application)
#
# Inline PEM material. The private key and passphrase land in Terraform state
# (no write-only argument exists in the provider); prefer OCI Certificates
# service OCIDs in ssl_configuration.certificate_ids where possible.
################################################################################

resource "oci_load_balancer_certificate" "this" {
  for_each = local.create_lb ? local.certificate_keys : toset([])

  load_balancer_id   = oci_load_balancer_load_balancer.this[0].id
  certificate_name   = each.key
  public_certificate = var.certificates[each.key].public_certificate
  private_key        = var.certificates[each.key].private_key
  ca_certificate     = var.certificates[each.key].ca_certificate
  passphrase         = var.certificates[each.key].passphrase

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }
}

################################################################################
# Custom SSL cipher suites (application)
################################################################################

resource "oci_load_balancer_ssl_cipher_suite" "this" {
  for_each = local.create_lb ? var.ssl_cipher_suites : {}

  load_balancer_id = oci_load_balancer_load_balancer.this[0].id
  name             = each.key
  ciphers          = each.value

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }
}
