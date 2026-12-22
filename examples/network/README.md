# Network load balancer

Configuration in this directory creates a VCN with one public subnet and a
public network load balancer in it (`load_balancer_type = "network"`): one TCP
listener on port 443, passed through to two backends with a five-tuple hash. A
dedicated security list on the public subnet opens port 443 to the internet.

Backends here are IP addresses that do not need to exist (their health check
reports them as critical). A backend can also be a compute instance by OCID:
set `target_id` instead of `ip_address`.

## Usage

```bash
$ terraform init
$ terraform plan
$ terraform apply
```

Set `TF_VAR_compartment_id`. The example runs in `us-ashburn-1`. Run
`terraform destroy` when you are done.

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
| <a name="module_nlb"></a> [nlb](#module\_nlb) | ../../ | n/a |
| <a name="module_vcn"></a> [vcn](#module\_vcn) | terraform-oci-modules/vcn/oci | ~> 0.8 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_compartment_id"></a> [compartment\_id](#input\_compartment\_id) | The OCID of the compartment to create the VCN and network load balancer in | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_backend_sets"></a> [backend\_sets](#output\_backend\_sets) | Curated backend set attributes, with their backends |
| <a name="output_id"></a> [id](#output\_id) | OCID of the network load balancer |
| <a name="output_ip_address_details"></a> [ip\_address\_details](#output\_ip\_address\_details) | IP addresses of the network load balancer, with IP version and visibility |
| <a name="output_listeners"></a> [listeners](#output\_listeners) | Curated listener attributes |
| <a name="output_vcn_id"></a> [vcn\_id](#output\_vcn\_id) | OCID of the supporting VCN |
<!-- END_TF_DOCS -->
