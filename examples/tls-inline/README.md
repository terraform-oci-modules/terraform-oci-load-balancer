# Load balancer with an inline certificate bundle

Configuration in this directory creates a VCN with one public subnet and a
public flexible load balancer with an HTTPS listener on 443 (opened to the
internet by a dedicated security list on the public subnet). TLS uses a
certificate bundle uploaded to the load balancer itself (`certificates` plus
`ssl_configuration.certificate_key`), here a self-signed certificate generated
by the `hashicorp/tls` provider.

> **Key material lands in Terraform state.** The OCI provider has no
> write-only argument for a certificate bundle's `private_key` or `passphrase`.
> The module marks the `certificates` input sensitive, which only redacts plan
> output. In this example the key is in state twice (`tls_private_key` and the
> bundle). For real workloads use a certificate from the OCI Certificates
> service by OCID (`ssl_configuration.certificate_ids`), as in the `complete`
> example.

## Usage

```bash
$ terraform init
$ terraform plan
$ terraform apply
```

Set `TF_VAR_compartment_id`. Browsers will warn about the self-signed
certificate. Run `terraform destroy` when you are done.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.7 |
| <a name="requirement_oci"></a> [oci](#requirement\_oci) | >= 9.16.0 |
| <a name="requirement_tls"></a> [tls](#requirement\_tls) | >= 4.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_tls"></a> [tls](#provider\_tls) | >= 4.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_lb"></a> [lb](#module\_lb) | ../../ | n/a |
| <a name="module_vcn"></a> [vcn](#module\_vcn) | terraform-oci-modules/vcn/oci | ~> 0.8 |

## Resources

| Name | Type |
| ---- | ---- |
| [tls_private_key.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/private_key) | resource |
| [tls_self_signed_cert.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/self_signed_cert) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_compartment_id"></a> [compartment\_id](#input\_compartment\_id) | The OCID of the compartment to create the VCN and load balancer in | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_certificate_names"></a> [certificate\_names](#output\_certificate\_names) | Certificate bundle names on the load balancer (never the material) |
| <a name="output_id"></a> [id](#output\_id) | OCID of the load balancer |
| <a name="output_ip_addresses"></a> [ip\_addresses](#output\_ip\_addresses) | IP addresses of the load balancer |
| <a name="output_listeners"></a> [listeners](#output\_listeners) | Curated listener attributes |
<!-- END_TF_DOCS -->
