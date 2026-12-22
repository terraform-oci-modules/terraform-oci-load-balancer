# Simple load balancer

Configuration in this directory creates a VCN with one public subnet and a
public flexible load balancer (10 Mbps) in it, with one HTTP listener on port 80
forwarding to one backend set with one backend. A dedicated security list on
the public subnet opens port 80 to the internet.

The backend IP does not need to exist. OCI creates the backend and its health
check reports it as critical until something answers on that address.

## Usage

```bash
$ terraform init
$ terraform plan
$ terraform apply
```

Set `TF_VAR_compartment_id`. The example runs in `us-ashburn-1`; change
`local.region` to use another region. Run `terraform destroy` when you are done:
a load balancer is deleted immediately and bills while it exists.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.7 |
| <a name="requirement_oci"></a> [oci](#requirement\_oci) | >= 9.16.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_lb"></a> [lb](#module\_lb) | ../../ | n/a |
| <a name="module_vcn"></a> [vcn](#module\_vcn) | terraform-oci-modules/vcn/oci | ~> 0.8 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_compartment_id"></a> [compartment\_id](#input\_compartment\_id) | The OCID of the compartment to create the VCN and load balancer in | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_backend_sets"></a> [backend\_sets](#output\_backend\_sets) | Curated backend set attributes, with their backends |
| <a name="output_id"></a> [id](#output\_id) | OCID of the load balancer |
| <a name="output_ip_addresses"></a> [ip\_addresses](#output\_ip\_addresses) | IP addresses of the load balancer |
| <a name="output_listeners"></a> [listeners](#output\_listeners) | Curated listener attributes |
| <a name="output_vcn_id"></a> [vcn\_id](#output\_vcn\_id) | OCID of the supporting VCN |
<!-- END_TF_DOCS -->
