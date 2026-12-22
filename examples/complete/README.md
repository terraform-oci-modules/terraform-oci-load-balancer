# Complete load balancer

Configuration in this directory creates a VCN (public and private subnets, with
ports 80 and 443 and ping opened on a dedicated public security list), a reserved
public IP, and a public flexible load balancer that uses most of what the module
offers:

- **HTTP (80)** redirects every request to HTTPS with a rule set.
- **HTTPS (443, HTTP2)** terminates TLS with a certificate from the OCI
  Certificates service (`certificate_ids`), TLS 1.2 and 1.3 only, a predefined
  HTTP2 cipher suite and a 120 s idle timeout.
- **Two virtual hosts** (`www.` and `api.` under `domain_name`).
- **Security headers** added and the `Server` header removed by a rule set.
- **Path routing**: a routing policy sends `/api*` to the `api` backend set and
  everything else to `web`.
- **Cookie stickiness** (load balancer cookie) on the `web` backend set.
- **Request IDs** in an `X-Request-Id` header, and bandwidth from 10 to 100 Mbps.

## Usage

```bash
$ terraform init
$ terraform plan
$ terraform apply
```

Set `TF_VAR_compartment_id` and `TF_VAR_certificate_id` (a certificate issued
or imported in the OCI Certificates service, valid for the two hostnames). The
load balancer needs IAM permission to read that certificate. To try TLS without
the Certificates service, see the `tls-inline` example.

The backend IPs in the private subnet do not need to exist; their health checks
report them as critical.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.7 |
| <a name="requirement_oci"></a> [oci](#requirement\_oci) | >= 9.16.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_oci"></a> [oci](#provider\_oci) | >= 9.16.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_lb"></a> [lb](#module\_lb) | ../../ | n/a |
| <a name="module_vcn"></a> [vcn](#module\_vcn) | terraform-oci-modules/vcn/oci | ~> 0.8 |

## Resources

| Name | Type |
| ---- | ---- |
| [oci_core_public_ip.lb](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_public_ip) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_certificate_id"></a> [certificate\_id](#input\_certificate\_id) | OCID of a certificate in the OCI Certificates service, valid for the hostnames under domain\_name | `string` | n/a | yes |
| <a name="input_compartment_id"></a> [compartment\_id](#input\_compartment\_id) | The OCID of the compartment to create the VCN, reserved IP and load balancer in | `string` | n/a | yes |
| <a name="input_domain_name"></a> [domain\_name](#input\_domain\_name) | Domain the virtual hosts live under (www.<domain\_name> and api.<domain\_name>) | `string` | `"example.com"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_backend_sets"></a> [backend\_sets](#output\_backend\_sets) | Curated backend set attributes, with their backends |
| <a name="output_hostnames"></a> [hostnames](#output\_hostnames) | Curated hostname attributes |
| <a name="output_id"></a> [id](#output\_id) | OCID of the load balancer |
| <a name="output_ip_addresses"></a> [ip\_addresses](#output\_ip\_addresses) | IP addresses of the load balancer (the reserved public IP) |
| <a name="output_listeners"></a> [listeners](#output\_listeners) | Curated listener attributes |
| <a name="output_reserved_ip_ids"></a> [reserved\_ip\_ids](#output\_reserved\_ip\_ids) | OCIDs of the reserved public IPs on the load balancer |
| <a name="output_routing_policies"></a> [routing\_policies](#output\_routing\_policies) | Curated routing policy attributes |
| <a name="output_rule_sets"></a> [rule\_sets](#output\_rule\_sets) | Curated rule set attributes |
<!-- END_TF_DOCS -->
