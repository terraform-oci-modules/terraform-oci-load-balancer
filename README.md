# OCI Load Balancer Terraform Module

Terraform module which creates a **Load Balancer** or a **Network Load
Balancer** on Oracle Cloud Infrastructure (OCI), with its listeners, backend
sets, backends, and (for the Load Balancer) hostnames, rule sets, routing
policies, certificate bundles and cipher suites.

Available on the [Terraform Registry](https://registry.terraform.io/modules/terraform-oci-modules/load-balancer/oci) and the [OpenTofu Registry](https://search.opentofu.org/module/terraform-oci-modules/load-balancer/oci). The same `source` works with `terraform init` and `tofu init`.

## Usage

### Load Balancer (layer 7)

```hcl
module "lb" {
  source  = "terraform-oci-modules/load-balancer/oci"
  version = "~> 0.1"

  name           = "web"
  compartment_id = var.compartment_id
  subnet_ids     = [var.public_subnet_id]

  backend_sets = {
    web = {
      policy         = "ROUND_ROBIN"
      health_checker = { protocol = "HTTP", port = 8080, url_path = "/health" }
      backends = {
        web1 = { ip_address = "10.0.10.10", port = 8080 }
        web2 = { ip_address = "10.0.10.11", port = 8080 }
      }
    }
  }

  listeners = {
    https = {
      port            = 443
      protocol        = "HTTP"
      backend_set_key = "web"
      ssl_configuration = {
        certificate_ids = [var.certificate_id] # OCI Certificates service
        protocols       = ["TLSv1.2", "TLSv1.3"]
      }
    }
  }

  tags = { Terraform = "true" }
}
```

### Network Load Balancer (layer 4 pass-through)

```hcl
module "nlb" {
  source  = "terraform-oci-modules/load-balancer/oci"
  version = "~> 0.1"

  load_balancer_type = "network"

  name           = "tcp"
  compartment_id = var.compartment_id
  subnet_id      = var.public_subnet_id

  backend_sets = {
    tcp = {
      policy         = "FIVE_TUPLE"
      health_checker = { protocol = "TCP", port = 5432 }
      backends = {
        db1 = { target_id = var.instance_id, port = 5432 } # or ip_address
      }
    }
  }

  listeners = {
    tcp = { port = 5432, protocol = "TCP", backend_set_key = "tcp" }
  }
}
```

## Choosing the type

`load_balancer_type` picks the OCI service. The same `listeners` and
`backend_sets` maps serve both; the variable descriptions mark which fields
belong to which type. Setting a field that only exists on the other type fails
the plan with an error that names it, instead of being silently ignored.

| | `application` (default) | `network` |
| --- | --- | --- |
| OCI service | Load Balancer, `flexible` shape | Network Load Balancer |
| Listener protocols | `HTTP`, `HTTP2`, `TCP`, `GRPC`, `HTTP3` | `ANY`, `TCP`, `UDP`, `TCP_AND_UDP`, `L3IP` |
| Backend set policies | `ROUND_ROBIN`, `LEAST_CONNECTIONS`, `IP_HASH` | `TWO_TUPLE`, `THREE_TUPLE`, `FIVE_TUPLE` |
| Health check protocols | `HTTP`, `TCP` | `HTTP`, `HTTPS`, `TCP`, `UDP`, `DNS` |
| Placement | `subnet_ids` (list) | `subnet_id` |
| Backends | `ip_address` + `port` | `ip_address` or `target_id` (instance OCID) + `port` |
| TLS termination, hostnames, rule sets, routing policies | yes | no (pass-through) |

There is no `HTTPS` listener protocol on OCI: use `HTTP` (or `HTTP2`) plus
`ssl_configuration`. Bandwidth of the flexible shape is `shape_details`
(10 to 8000 Mbps, default 10 / 10).

## Names and keys

Every map key is the OCI name of what it creates (listeners, backend sets,
hostnames, rule sets, routing policies, certificates, cipher suites). OCI does
not allow renaming these, so **renaming a key replaces the object**. References
between them use keys: `backend_set_key`, `hostname_keys`, `rule_set_keys`,
`routing_policy_key`, `ssl_configuration.certificate_key` and
`routing_policies[*].rules[*].backend_set_key`. A key that does not exist fails
the plan.

OCI's name rules differ by object. Rule set names, routing policy names and
routing rule names allow only letters, digits and underscores (no dashes), not
starting with a digit; the other keys also allow dashes. The module checks
both at plan time.

Two exceptions, because OCI owns the name: a backend's key is a Terraform key
only (OCI names a backend after its address and port), and
`ssl_configuration.cipher_suite_name` takes the OCI name, since it can be a
predefined suite (such as `oci-default-http2-tls-12-13-ssl-cipher-suite-v1`)
as well as one from `ssl_cipher_suites`.

## Routing (application only)

AWS listener rules are one object; on OCI they are three:

- **Routing policies** pick a backend set by condition. `rules` is an ordered
  list (first match wins), each with a condition in OCI's routing policy
  language, for example `any(http.request.url.path sw (i '/api'))`.
- **Rule sets** change requests and responses: add, extend or remove headers,
  redirect, allow by source IP or VCN, restrict HTTP methods, limit connections
  per IP, header size limits.
- **Hostnames** are virtual hosts on a listener. Several listeners on the same
  port with different hostnames and certificates give you SNI.

```hcl
hostnames = { api = "api.example.com" }

rule_sets = {
  https_redirect = {
    items = [{
      action        = "REDIRECT"
      response_code = 301
      conditions    = [{ attribute_name = "PATH", attribute_value = "/", operator = "PREFIX_MATCH" }]
      redirect_uri  = { protocol = "HTTPS", port = 443 }
    }]
  }
}

routing_policies = {
  paths = {
    rules = [
      { name = "api", condition = "any(http.request.url.path sw (i '/api'))", backend_set_key = "api" },
      { name = "default", condition = "any(http.request.url.path sw '/')", backend_set_key = "web" },
    ]
  }
}
```

Attach them with `listeners[*].hostname_keys`, `rule_set_keys` and
`routing_policy_key`. See the [complete](examples/complete) example.

## Backend health (application only)

- **Dynamic weights**: with `health_checker.is_dynamic_backend_weight_enabled`,
  each backend sets its own weight (0 to 100) in the `X-Dynamic-Backend-Weight`
  header of its HTTP health check response. `default_weight` applies when the
  header is missing or invalid.
- **Ping**: `icmp_backend_set_key` makes the answer to ping depend on the health
  of one backend set. A listener must be able to reach that backend set, and an
  NSG or security list must let ICMP type 8 (echo request) in.
  To retire that backend set, point `icmp_backend_set_key` at another one and
  apply, then remove the old backend set and its listener in a second apply. In
  a single apply Terraform deletes them before it updates the ping setting:
  OCI refuses, and the apply stops with the old set's backends already deleted.

## Certificates (application only)

Two ways to give a listener (or a backend set, for TLS to the backends) a
certificate. Set exactly one on a listener:

| | `ssl_configuration.certificate_ids` | `certificates` + `ssl_configuration.certificate_key` |
| --- | --- | --- |
| Source | OCI Certificates service, by OCID (one per listener, an OCI API limit) | PEM bundle uploaded to the load balancer |
| Key material in Terraform state? | no | **yes**: the OCI provider has no write-only argument for `private_key` or `passphrase` |
| Use when | always, if you can | tests, or certificates you cannot import into the Certificates service |

The `certificates` input is marked sensitive, which redacts plan output only.
The `certificate_names` output lists bundle names, never the material.

## Network access

The module attaches existing network security groups
(`network_security_group_ids`) and never creates them. Allow the listener
ports in, and allow the load balancer to reach the backend ports, in the NSGs
or the subnet security lists.

## Tags

| Variable       | OCI tag type    |
| -------------- | --------------- |
| `tags`         | `freeform_tags` |
| `defined_tags` | `defined_tags`  |

Tags go on the load balancer (child objects have no tags on OCI). They are
applied at create time and later changes are ignored
(`lifecycle { ignore_changes = [defined_tags, freeform_tags] }`), matching the
sibling OCI modules.

## What this module does not do

Out of scope, each belongs to another module: network security groups, DNS
records (use the `ip_addresses` output), WAF policies, access and error logs
(Logging service), and certificate issuance (Certificates service). Not
implemented yet: path route sets (routing policies cover path matching), Zero
Trust Packet Routing `security_attributes`, and the NLB unified backend set
resource. See [docs/feature_parity.md](docs/feature_parity.md).

## Examples

- [simple](examples/simple) - Public Load Balancer, one HTTP listener, one backend
- [network](examples/network) - Public Network Load Balancer, TCP pass-through to two backends
- [complete](examples/complete) - Reserved IP, HTTP to HTTPS redirect, TLS from the Certificates service, virtual hosts, security headers, path routing, cookie stickiness, dynamic backend weights, health-based ping
- [tls-inline](examples/tls-inline) - HTTPS with a certificate bundle uploaded to the load balancer

## Wrappers

- [wrappers](wrappers) - Terragrunt-style `for_each` wrapper for the root module

## Testing

The suite runs against a mocked OCI provider (`terraform test`): no
credentials, no real resources, no cost. CI runs it on the lowest supported
Terraform, the latest Terraform and the latest OpenTofu. See
[docs/testing.md](docs/testing.md).

## Coming from AWS

Designed to be familiar to users of the [terraform-aws-modules/alb/aws](https://github.com/terraform-aws-modules/terraform-aws-alb)
module, mapped to the primitives OCI actually has. OCI has two separate
services where AWS has one, a backend set belongs to one load balancer, a
backend is an IP and port, routing is split across routing policies and rule
sets, and a load balancer has IP addresses but no DNS name.

See [docs/feature_parity.md](docs/feature_parity.md) for the full comparison
against `terraform-aws-modules/alb/aws`.

## Related Projects

### Other OCI modules

Oracle maintains official load balancer building blocks under
[oracle-terraform-modules](https://github.com/oracle-terraform-modules).

**When to use this module:**
- You are migrating from AWS and want the same module layout and interface as `terraform-aws-modules/alb/aws`
- You want a consistent interface across AWS and OCI infrastructure

### Disclaimer

This is an independent community module and is **not affiliated with, endorsed by, or supported by Oracle Corporation**. Oracle Cloud Infrastructure (OCI) is a trademark of Oracle Corporation. This module uses the publicly available [OCI Terraform provider](https://registry.terraform.io/providers/oracle/oci/latest) under its Mozilla Public License 2.0.

## License

[Apache 2.0](LICENSE)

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

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [oci_load_balancer_backend.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_backend) | resource |
| [oci_load_balancer_backend_set.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_backend_set) | resource |
| [oci_load_balancer_certificate.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_certificate) | resource |
| [oci_load_balancer_hostname.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_hostname) | resource |
| [oci_load_balancer_listener.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_listener) | resource |
| [oci_load_balancer_load_balancer.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_load_balancer) | resource |
| [oci_load_balancer_load_balancer_icmp_config.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_load_balancer_icmp_config) | resource |
| [oci_load_balancer_load_balancer_routing_policy.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_load_balancer_routing_policy) | resource |
| [oci_load_balancer_rule_set.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_rule_set) | resource |
| [oci_load_balancer_ssl_cipher_suite.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/load_balancer_ssl_cipher_suite) | resource |
| [oci_network_load_balancer_backend.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/network_load_balancer_backend) | resource |
| [oci_network_load_balancer_backend_set.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/network_load_balancer_backend_set) | resource |
| [oci_network_load_balancer_listener.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/network_load_balancer_listener) | resource |
| [oci_network_load_balancer_network_load_balancer.this](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/network_load_balancer_network_load_balancer) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_assigned_ipv6"></a> [assigned\_ipv6](#input\_assigned\_ipv6) | `network` only. A fixed IPv6 address from the subnet for the network load balancer | `string` | `null` | no |
| <a name="input_assigned_private_ipv4"></a> [assigned\_private\_ipv4](#input\_assigned\_private\_ipv4) | `network` only. A fixed private IPv4 address from the subnet for the network load balancer | `string` | `null` | no |
| <a name="input_backend_sets"></a> [backend\_sets](#input\_backend\_sets) | Map of backend sets, keyed by name (the OCI backend set name, which cannot<br/>be changed). The AWS target group analog.<br/><br/>Per entry (both types unless marked):<br/>  policy         : LB: ROUND\_ROBIN \| LEAST\_CONNECTIONS \| IP\_HASH.<br/>                   NLB: TWO\_TUPLE \| THREE\_TUPLE \| FIVE\_TUPLE.<br/>  health\_checker : required. protocol (LB: HTTP \| TCP; NLB: HTTP \| HTTPS \|<br/>                   TCP \| UDP \| DNS), port, url\_path, return\_code,<br/>                   response\_body\_regex, retries, interval\_in\_millis,<br/>                   timeout\_in\_millis.<br/>                   LB only: is\_force\_plain\_text,<br/>                   is\_dynamic\_backend\_weight\_enabled (HTTP checks only: the<br/>                   backend sets its own weight, 0-100, in the<br/>                   X-Dynamic-Backend-Weight header of its health check<br/>                   response) and default\_weight (1-100, used when that<br/>                   header is missing or invalid; OCI defaults to 1).<br/>                   NLB only: request\_data, response\_data, dns.<br/>  backends       : map of backends. The key is a Terraform key only; OCI<br/>                   names a backend after its address and port.<br/>                     ip\_address : required for LB.<br/>                     target\_id  : NLB only, an instance OCID (instead of<br/>                                  or as well as ip\_address).<br/>                     port, weight, backup, drain, offline.<br/>                     max\_connections : LB only.<br/>  LB only: backend\_max\_connections, ssl\_configuration (TLS to the<br/>           backends; verify\_peer\_certificate defaults to true only<br/>           when trusted\_certificate\_authority\_ids is set),<br/>           lb\_cookie\_session\_persistence\_configuration or<br/>           session\_persistence\_configuration (not both).<br/>  NLB only: ip\_version, is\_preserve\_source, is\_fail\_open,<br/>            is\_instant\_failover\_enabled,<br/>            is\_instant\_failover\_tcp\_reset\_enabled,<br/>            are\_operationally\_active\_backends\_preferred. | <pre>map(object({<br/>    policy = string<br/>    health_checker = object({<br/>      protocol            = string<br/>      port                = optional(number)<br/>      url_path            = optional(string)<br/>      return_code         = optional(number)<br/>      response_body_regex = optional(string)<br/>      retries             = optional(number)<br/>      interval_in_millis  = optional(number)<br/>      timeout_in_millis   = optional(number)<br/>      is_force_plain_text = optional(bool)<br/>      request_data        = optional(string)<br/>      response_data       = optional(string)<br/><br/>      is_dynamic_backend_weight_enabled = optional(bool)<br/>      default_weight                    = optional(number)<br/><br/>      dns = optional(object({<br/>        domain_name        = string<br/>        query_class        = optional(string)<br/>        query_type         = optional(string)<br/>        rcodes             = optional(list(string))<br/>        transport_protocol = optional(string)<br/>      }))<br/>    })<br/><br/>    backends = optional(map(object({<br/>      ip_address      = optional(string)<br/>      target_id       = optional(string)<br/>      port            = number<br/>      weight          = optional(number)<br/>      backup          = optional(bool)<br/>      drain           = optional(bool)<br/>      offline         = optional(bool)<br/>      max_connections = optional(number)<br/>    })), {})<br/><br/>    backend_max_connections = optional(number)<br/>    lb_cookie_session_persistence_configuration = optional(object({<br/>      cookie_name        = optional(string)<br/>      disable_fallback   = optional(bool)<br/>      domain             = optional(string)<br/>      is_http_only       = optional(bool)<br/>      is_secure          = optional(bool)<br/>      max_age_in_seconds = optional(number)<br/>      path               = optional(string)<br/>    }))<br/>    session_persistence_configuration = optional(object({<br/>      cookie_name      = string<br/>      disable_fallback = optional(bool)<br/>    }))<br/>    ssl_configuration = optional(object({<br/>      certificate_ids                   = optional(list(string))<br/>      certificate_key                   = optional(string)<br/>      cipher_suite_name                 = optional(string)<br/>      protocols                         = optional(list(string))<br/>      server_order_preference           = optional(string)<br/>      trusted_certificate_authority_ids = optional(list(string))<br/>      verify_depth                      = optional(number)<br/>      verify_peer_certificate           = optional(bool)<br/>    }))<br/><br/>    ip_version                                  = optional(string)<br/>    is_preserve_source                          = optional(bool)<br/>    is_fail_open                                = optional(bool)<br/>    is_instant_failover_enabled                 = optional(bool)<br/>    is_instant_failover_tcp_reset_enabled       = optional(bool)<br/>    are_operationally_active_backends_preferred = optional(bool)<br/>  }))</pre> | `{}` | no |
| <a name="input_certificates"></a> [certificates](#input\_certificates) | `application` only. Map of certificate bundles to upload to the load<br/>balancer, keyed by name. Reference one from a listener or backend set with<br/>`ssl_configuration.certificate_key`. Per entry: public\_certificate,<br/>private\_key, ca\_certificate, passphrase (all PEM strings, all optional).<br/><br/>The whole input is sensitive and is redacted in plan output, but the<br/>private key and passphrase are still stored in Terraform state: the OCI<br/>provider has no write-only argument for them. Prefer a certificate from<br/>the OCI Certificates service (`ssl_configuration.certificate_ids`), which<br/>keeps key material out of state. | <pre>map(object({<br/>    public_certificate = optional(string)<br/>    private_key        = optional(string)<br/>    ca_certificate     = optional(string)<br/>    passphrase         = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_compartment_id"></a> [compartment\_id](#input\_compartment\_id) | The OCID of the compartment to create the load balancer in | `string` | n/a | yes |
| <a name="input_create"></a> [create](#input\_create) | Controls if resources should be created (master switch - affects all resources) | `bool` | `true` | no |
| <a name="input_defined_tags"></a> [defined\_tags](#input\_defined\_tags) | A map of defined tags (namespace.key = value) to add to the load balancer. Applied at create time only (changes are ignored, matching the sibling OCI modules) | `map(string)` | `{}` | no |
| <a name="input_hostnames"></a> [hostnames](#input\_hostnames) | `application` only. Map of virtual hostnames, name => hostname (for example `app = "app.example.com"`). Attach to listeners with `listeners[*].hostname_keys` | `map(string)` | `{}` | no |
| <a name="input_icmp_backend_set_key"></a> [icmp\_backend\_set\_key](#input\_icmp\_backend\_set\_key) | `application` only. Key in `backend_sets` whose health decides whether the load balancer answers ping. A listener must be able to reach it (`backend_set_key` or its routing policy). Leave null for the OCI default, where ping does not depend on backend health | `string` | `null` | no |
| <a name="input_ip_mode"></a> [ip\_mode](#input\_ip\_mode) | `application` only. IP version of the load balancer: IPV4 or IPV6 (dual stack) | `string` | `null` | no |
| <a name="input_ipv6subnet_cidr"></a> [ipv6subnet\_cidr](#input\_ipv6subnet\_cidr) | `application` only. The IPv6 CIDR of the subnet to take the load balancer's IPv6 address from | `string` | `null` | no |
| <a name="input_is_delete_protection_enabled"></a> [is\_delete\_protection\_enabled](#input\_is\_delete\_protection\_enabled) | `application` only. When true, OCI refuses to delete the load balancer until this is turned off. The AWS `enable_deletion_protection` analog | `bool` | `null` | no |
| <a name="input_is_preserve_source_destination"></a> [is\_preserve\_source\_destination](#input\_is\_preserve\_source\_destination) | `network` only. When true, the network load balancer keeps the client source and destination addresses in the packets it forwards | `bool` | `null` | no |
| <a name="input_is_private"></a> [is\_private](#input\_is\_private) | Whether the load balancer gets only a VCN-local (private) IP address. The inverse of the AWS `internal` flag, with the same default (public) | `bool` | `false` | no |
| <a name="input_is_request_id_enabled"></a> [is\_request\_id\_enabled](#input\_is\_request\_id\_enabled) | `application` only. Whether HTTP listeners add a request ID header to each request | `bool` | `null` | no |
| <a name="input_is_symmetric_hash_enabled"></a> [is\_symmetric\_hash\_enabled](#input\_is\_symmetric\_hash\_enabled) | `network` only. Enables symmetric hashing (requires is\_preserve\_source\_destination) | `bool` | `null` | no |
| <a name="input_listeners"></a> [listeners](#input\_listeners) | Map of listeners, keyed by name (the OCI listener name, which cannot be<br/>changed).<br/><br/>Per entry (both types unless marked):<br/>  port            : listener port (0 is allowed on network for ANY / L3IP).<br/>  protocol        : LB: HTTP \| HTTP2 \| TCP \| GRPC \| HTTP3.<br/>                    NLB: ANY \| TCP \| UDP \| TCP\_AND\_UDP \| L3IP.<br/>                    There is no HTTPS protocol on OCI: use HTTP (or HTTP2)<br/>                    plus ssl\_configuration.<br/>  backend\_set\_key : key in var.backend\_sets for the default action.<br/>  LB only:<br/>    ssl\_configuration        : terminate TLS. Set exactly one of<br/>                               certificate\_ids (one OCI Certificates<br/>                               service OCID) or certificate\_key (a key in<br/>                               var.certificates). Also cipher\_suite\_name<br/>                               (a predefined suite or a key in<br/>                               var.ssl\_cipher\_suites), protocols,<br/>                               server\_order\_preference,<br/>                               has\_session\_resumption, mutual TLS via<br/>                               verify\_peer\_certificate / verify\_depth /<br/>                               trusted\_certificate\_authority\_ids.<br/>                               verify\_peer\_certificate defaults to true<br/>                               only when trusted CAs are given (the<br/>                               provider's own default is always true).<br/>    connection\_configuration : idle\_timeout\_in\_seconds,<br/>                               backend\_tcp\_proxy\_protocol\_version (1 or 2),<br/>                               backend\_tcp\_proxy\_protocol\_options.<br/>    hostname\_keys            : keys in var.hostnames (virtual hosts / SNI).<br/>    rule\_set\_keys            : keys in var.rule\_sets.<br/>    routing\_policy\_key       : key in var.routing\_policies.<br/>  NLB only: ip\_version, is\_ppv2enabled, tcp\_idle\_timeout,<br/>            udp\_idle\_timeout, l3ip\_idle\_timeout. | <pre>map(object({<br/>    port            = number<br/>    protocol        = string<br/>    backend_set_key = string<br/><br/>    ssl_configuration = optional(object({<br/>      certificate_ids                   = optional(list(string))<br/>      certificate_key                   = optional(string)<br/>      cipher_suite_name                 = optional(string)<br/>      protocols                         = optional(list(string))<br/>      server_order_preference           = optional(string)<br/>      has_session_resumption            = optional(bool)<br/>      trusted_certificate_authority_ids = optional(list(string))<br/>      verify_depth                      = optional(number)<br/>      verify_peer_certificate           = optional(bool)<br/>    }))<br/>    connection_configuration = optional(object({<br/>      idle_timeout_in_seconds            = number<br/>      backend_tcp_proxy_protocol_version = optional(number)<br/>      backend_tcp_proxy_protocol_options = optional(list(string))<br/>    }))<br/>    hostname_keys      = optional(list(string), [])<br/>    rule_set_keys      = optional(list(string), [])<br/>    routing_policy_key = optional(string)<br/><br/>    ip_version        = optional(string)<br/>    is_ppv2enabled    = optional(bool)<br/>    tcp_idle_timeout  = optional(number)<br/>    udp_idle_timeout  = optional(number)<br/>    l3ip_idle_timeout = optional(number)<br/>  }))</pre> | `{}` | no |
| <a name="input_load_balancer_type"></a> [load\_balancer\_type](#input\_load\_balancer\_type) | Which OCI service to use. `application` creates a flexible Load Balancer<br/>(`oci_load_balancer_*`, layer 7 plus TCP proxying). `network` creates a<br/>Network Load Balancer (`oci_network_load_balancer_*`, layer 3/4<br/>pass-through). Inputs that only exist on the other type are rejected at<br/>plan time. | `string` | `"application"` | no |
| <a name="input_name"></a> [name](#input\_name) | Display name of the load balancer. Mutable and not required to be unique | `string` | n/a | yes |
| <a name="input_network_security_group_ids"></a> [network\_security\_group\_ids](#input\_network\_security\_group\_ids) | OCIDs of existing network security groups to attach. The module never creates NSGs | `list(string)` | `[]` | no |
| <a name="input_nlb_ip_version"></a> [nlb\_ip\_version](#input\_nlb\_ip\_version) | `network` only. IP version of the network load balancer: IPV4, IPV4\_AND\_IPV6 or IPV6 | `string` | `null` | no |
| <a name="input_request_id_header"></a> [request\_id\_header](#input\_request\_id\_header) | `application` only. Name of the request ID header. Must start with `X-` | `string` | `null` | no |
| <a name="input_reserved_ips"></a> [reserved\_ips](#input\_reserved\_ips) | OCIDs of reserved public IPs to assign to a public load balancer, instead of an ephemeral IP | `list(string)` | `[]` | no |
| <a name="input_routing_policies"></a> [routing\_policies](#input\_routing\_policies) | `application` only. Map of routing policies, keyed by name. Attach to a<br/>listener with `listeners[*].routing_policy_key`. The AWS listener rule<br/>conditions analog. OCI allows only letters, digits and underscores in<br/>policy and rule names (no dashes), not starting with a digit.<br/><br/>Per entry:<br/>  condition\_language\_version : V1 (the only version; the default).<br/>  rules : ordered list (order is priority). Each rule has a `name`, a<br/>          `condition` expression (passed through as written, for example<br/>          `any(http.request.url.path sw (i '/api'))`) and a<br/>          `backend_set_key` to forward matching requests to. | <pre>map(object({<br/>    condition_language_version = optional(string, "V1")<br/>    rules = list(object({<br/>      name            = string<br/>      condition       = string<br/>      backend_set_key = string<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_rule_sets"></a> [rule\_sets](#input\_rule\_sets) | `application` only. Map of rule sets, keyed by name. Attach to listeners with<br/>`listeners[*].rule_set_keys`. OCI allows only letters, digits and<br/>underscores in a rule set name (no dashes), not starting with a digit.<br/><br/>Per entry, `items` is a list of rules. Each item sets `action`, one of<br/>ADD\_HTTP\_REQUEST\_HEADER, EXTEND\_HTTP\_REQUEST\_HEADER\_VALUE,<br/>REMOVE\_HTTP\_REQUEST\_HEADER, ADD\_HTTP\_RESPONSE\_HEADER,<br/>EXTEND\_HTTP\_RESPONSE\_HEADER\_VALUE, REMOVE\_HTTP\_RESPONSE\_HEADER, ALLOW,<br/>CONTROL\_ACCESS\_USING\_HTTP\_METHODS, REDIRECT, HTTP\_HEADER,<br/>IP\_BASED\_MAX\_CONNECTIONS, plus the fields that action uses:<br/>  header, value, prefix, suffix         : header actions.<br/>  allowed\_methods, status\_code          : CONTROL\_ACCESS\_USING\_HTTP\_METHODS.<br/>  redirect\_uri, response\_code           : REDIRECT (301, 302, 303, 307, 308).<br/>  conditions                            : ALLOW / REDIRECT. attribute\_name is<br/>                                          PATH, SOURCE\_IP\_ADDRESS,<br/>                                          SOURCE\_VCN\_ID or<br/>                                          SOURCE\_VCN\_IP\_ADDRESS; operator<br/>                                          (PATH only) is EXACT\_MATCH,<br/>                                          FORCE\_LONGEST\_PREFIX\_MATCH,<br/>                                          PREFIX\_MATCH or SUFFIX\_MATCH.<br/>  are\_invalid\_characters\_allowed,<br/>  http\_large\_header\_size\_in\_kb          : HTTP\_HEADER.<br/>  default\_max\_connections,<br/>  ip\_max\_connections                    : IP\_BASED\_MAX\_CONNECTIONS.<br/>  description                           : free text. | <pre>map(object({<br/>    items = list(object({<br/>      action                         = string<br/>      description                    = optional(string)<br/>      header                         = optional(string)<br/>      value                          = optional(string)<br/>      prefix                         = optional(string)<br/>      suffix                         = optional(string)<br/>      allowed_methods                = optional(list(string))<br/>      status_code                    = optional(number)<br/>      response_code                  = optional(number)<br/>      are_invalid_characters_allowed = optional(bool)<br/>      http_large_header_size_in_kb   = optional(number)<br/>      default_max_connections        = optional(number)<br/>      conditions = optional(list(object({<br/>        attribute_name  = string<br/>        attribute_value = string<br/>        operator        = optional(string)<br/>      })), [])<br/>      ip_max_connections = optional(list(object({<br/>        ip_addresses    = list(string)<br/>        max_connections = number<br/>      })), [])<br/>      redirect_uri = optional(object({<br/>        host     = optional(string)<br/>        path     = optional(string)<br/>        port     = optional(number)<br/>        protocol = optional(string)<br/>        query    = optional(string)<br/>      }))<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_shape_details"></a> [shape\_details](#input\_shape\_details) | `application` only. Bandwidth of the `flexible` shape in Mbps. The minimum is pre-provisioned; the maximum is a ceiling. Defaults to 10 / 10 when unset | <pre>object({<br/>    minimum_bandwidth_in_mbps = number<br/>    maximum_bandwidth_in_mbps = number<br/>  })</pre> | `null` | no |
| <a name="input_ssl_cipher_suites"></a> [ssl\_cipher\_suites](#input\_ssl\_cipher\_suites) | `application` only. Map of custom SSL cipher suites, name => list of cipher names. Reference one with `ssl_configuration.cipher_suite_name` | `map(list(string))` | `{}` | no |
| <a name="input_subnet_id"></a> [subnet\_id](#input\_subnet\_id) | `network` only. The subnet OCID to place the network load balancer in | `string` | `null` | no |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | `application` only. Subnet OCIDs to place the load balancer in (at least one; a regional subnet is the usual choice) | `list(string)` | `[]` | no |
| <a name="input_subnet_ipv6cidr"></a> [subnet\_ipv6cidr](#input\_subnet\_ipv6cidr) | `network` only. The IPv6 CIDR of the subnet to take the network load balancer's IPv6 address from | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | A map of freeform tags to add to the load balancer. Applied at create time only (changes are ignored, matching the sibling OCI modules) | `map(string)` | `{}` | no |
| <a name="input_timeouts"></a> [timeouts](#input\_timeouts) | Create / update / delete timeout overrides, applied to the load balancer and to every child resource (listeners, backend sets, backends, ...) | <pre>object({<br/>    create = optional(string)<br/>    update = optional(string)<br/>    delete = optional(string)<br/>  })</pre> | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_backend_sets"></a> [backend\_sets](#output\_backend\_sets) | Map of backend set key => curated attributes (id, name, policy, and backends: backend key => id, name, ip\_address, target\_id, port) |
| <a name="output_certificate_names"></a> [certificate\_names](#output\_certificate\_names) | Map of certificate key => certificate bundle name on the load balancer. Never the certificate material |
| <a name="output_hostnames"></a> [hostnames](#output\_hostnames) | Map of hostname key => curated attributes (id, name, hostname) |
| <a name="output_id"></a> [id](#output\_id) | OCID of the load balancer (application or network) |
| <a name="output_ip_address_details"></a> [ip\_address\_details](#output\_ip\_address\_details) | Per-address details: ip\_address, is\_public, ip\_version (network only) and reserved\_ip\_id |
| <a name="output_ip_addresses"></a> [ip\_addresses](#output\_ip\_addresses) | IP addresses of the load balancer. OCI load balancers have no DNS name: point a DNS record at these |
| <a name="output_listeners"></a> [listeners](#output\_listeners) | Map of listener key => curated attributes (id, name, port, protocol, default\_backend\_set\_name) |
| <a name="output_load_balancer_type"></a> [load\_balancer\_type](#output\_load\_balancer\_type) | The type that was created: application or network (null when create = false) |
| <a name="output_reserved_ip_ids"></a> [reserved\_ip\_ids](#output\_reserved\_ip\_ids) | OCIDs of the reserved public IPs assigned to the load balancer |
| <a name="output_routing_policies"></a> [routing\_policies](#output\_routing\_policies) | Map of routing policy key => curated attributes (id, name) |
| <a name="output_rule_sets"></a> [rule\_sets](#output\_rule\_sets) | Map of rule set key => curated attributes (id, name) |
| <a name="output_ssl_cipher_suites"></a> [ssl\_cipher\_suites](#output\_ssl\_cipher\_suites) | Map of cipher suite key => curated attributes (id, name) |
<!-- END_TF_DOCS -->
