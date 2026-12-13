# Load Balancer (AWS) to Load Balancer / Network Load Balancer (OCI) feature parity

Comparison against [`terraform-aws-modules/alb`](https://github.com/terraform-aws-modules/terraform-aws-alb)
v10.5.1. That module manages **one** `aws_lb` of type `application` or `network`,
its listeners and listener rules, its target groups and attachments, an optional
security group, Route 53 records and a WAF association. This module manages one
OCI load balancer of the matching type plus its children.

It is not a 1:1 mapping. The two clouds differ in ways that shape the interface:

- AWS has **one** service (ELBv2) with a `load_balancer_type` switch. OCI has
  **two separate services with different resources and different arguments**:
  - **Load Balancer** (`oci_load_balancer_*`, "flexible" shape): layer 7 for
    HTTP / HTTP2 / HTTP3 / GRPC, plus layer 4 TCP proxying. This is the ALB analog.
  - **Network Load Balancer** (`oci_network_load_balancer_*`): layer 3/4
    pass-through for TCP / UDP / TCP+UDP / any IP protocol. This is the NLB analog.

  This module keeps AWS's `load_balancer_type` switch (`"application"` default,
  `"network"`) so one call site covers both, as decided in the roadmap. The
  sections below say which type each feature applies to.
- An OCI load balancer **has no DNS name**. It has IP addresses only
  (`ip_address_details`). AWS's `dns_name` / `zone_id` outputs have no analog and
  `route53_records` has no home here (point a DNS record at the IP instead).
- AWS target groups are standalone objects with targets *attached*. OCI **backend
  sets** belong to one load balancer and are referenced **by name**, and a backend
  is an **IP address and port** (or, for the NLB only, an instance OCID).
  There are no instance-id, Lambda or ALB target types.
- AWS routes with **listener rules**. OCI splits this into three LB-only objects:
  **rule sets** (header edits, redirects, access control), **routing policies**
  (condition expressions that pick a backend set) and **path route sets** (the
  older path-only mechanism). None of them exist on the NLB.
- AWS terminates TLS with ACM certificates referenced by ARN. OCI terminates TLS
  with either an **inline certificate bundle** on the load balancer or a
  certificate from the **OCI Certificates service**, referenced by OCID.
- AWS network access is a **security group** the module can create. OCI uses
  **network security groups** (NSGs) or the subnet's security lists. This module
  accepts NSG OCIDs and never creates NSGs.

Gaps are split three ways:

- [Not applicable](#not-applicable-to-oci): no OCI equivalent, or the concept is
  expressed through a different service.
- [Out of scope](#out-of-scope): OCI supports it, this module deliberately does not.
- [Not yet implemented](#not-yet-implemented): the backlog.

Status values: `mapped` where the concept carries over, `n/a` where no OCI
equivalent exists, `OCI-only` for features with no AWS counterpart, `backlog` for
provider-supported features this module does not expose yet. **Type** is `LB`
(application), `NLB` (network) or `both`.

## Feature mapping

### Core / control

| Feature               | AWS                       | OCI                                                       | Type | Status   |
| --------------------- | ------------------------- | --------------------------------------------------------- | ---- | -------- |
| Create toggle         | `create`                  | `create`                                                  | both | mapped   |
| Type switch           | `load_balancer_type`      | `load_balancer_type` (`application` / `network`)          | both | mapped   |
| Name                  | `name` / `name_prefix`    | `name` (= `display_name`; no prefix, see note)            | both | mapped   |
| Target compartment    | AWS account (implicit)    | `compartment_id` (required)                               | both | mapped   |
| Placement             | `subnets`                 | LB: `subnet_ids` (list). NLB: `subnet_id` (single)        | both | mapped (differs) |
| Public or internal    | `internal`                | `is_private` (inverse sense)                              | both | mapped   |
| Freeform tags         | `tags`                    | `tags`                                                    | both | mapped   |
| Defined tags          | none                      | `defined_tags`                                            | both | OCI-only |
| Per-resource region   | `region`                  | none (the provider carries the region)                    | both | n/a      |
| Create / delete timeouts | `timeouts`             | `timeouts`, applied to the load balancer and every child  | both | mapped   |

> **Name is `display_name`, not an identifier.** An OCI display name is mutable
> and need not be unique, so `name_prefix` has nothing to avoid. It is dropped.
> Child names (listeners, backend sets, rule sets, ...) *are* identifiers: they are
> unique per load balancer and cannot be changed (verified in the SDK field docs),
> so this module uses the **map key** as the name and validates it
> (letters, digits, dashes, underscores).

> **Subnet count.** The SDK only says "an array of subnet OCIDs" and states no
> length. The module requires at least one entry in `subnet_ids` and leaves any
> further rule to the API, rather than guess one. The examples use a single
> regional subnet (the `terraform-oci-vcn` default).

### Load balancer resource

AWS resource: `aws_lb`. OCI: `oci_load_balancer_load_balancer` (LB) and
`oci_network_load_balancer_network_load_balancer` (NLB).

| Feature                    | AWS                                   | OCI                                                          | Type | Status   |
| -------------------------- | ------------------------------------- | ------------------------------------------------------------ | ---- | -------- |
| Bandwidth / capacity       | `minimum_load_balancer_capacity`      | LB: `shape_details` {min, max Mbps} on the `flexible` shape  | LB   | mapped (differs) |
| Shape                      | none                                  | `flexible` (the only shape the live service lists)           | LB   | OCI-only |
| IP address type            | `ip_address_type`                     | LB: `ip_mode` (`IPV4` / `IPV6`). NLB: `nlb_ip_version` (`IPV4` / `IPV4_AND_IPV6` / `IPV6`) | both | mapped (differs) |
| Fixed public IP            | `subnet_mapping[*].allocation_id` (EIP) | `reserved_ips` (reserved public IP OCIDs)                  | both | mapped   |
| Fixed private IP           | `subnet_mapping[*].private_ipv4_address` | NLB: `assigned_private_ipv4`                              | NLB  | mapped   |
| IPv6 subnet CIDR           | `subnet_mapping[*].ipv6_address`      | LB: `ipv6subnet_cidr`. NLB: `subnet_ipv6cidr`, `assigned_ipv6` | both | mapped   |
| Network access             | `security_groups`                     | `network_security_group_ids` (NSG OCIDs)                     | both | mapped (differs) |
| Delete protection          | `enable_deletion_protection`          | LB: `is_delete_protection_enabled`. NLB: none               | LB   | mapped   |
| Request ID header          | none                                  | LB: `is_request_id_enabled`, `request_id_header` (must start with `X-`) | LB | OCI-only |
| Preserve client addresses  | NLB: target group `preserve_client_ip` | NLB: `is_preserve_source_destination` (LB-level)            | NLB  | mapped (differs) |
| Symmetric hashing          | none                                  | NLB: `is_symmetric_hash_enabled`                              | NLB  | OCI-only |
| Zero Trust Packet Routing  | none                                  | `security_attributes`                                         | both | backlog  |
| Cross-zone balancing       | `enable_cross_zone_load_balancing`    | none (OCI load balancers are regional)                        | both | n/a      |

> **Capacity is bandwidth, not LCUs.** `minimum_load_balancer_capacity` reserves
> LCUs; OCI's `flexible` shape takes a minimum and maximum bandwidth in Mbps
> instead. They share a purpose (pre-warming) but not a unit, so the OCI input is
> named after what it is: `shape_details = { minimum_bandwidth_in_mbps, maximum_bandwidth_in_mbps }`.

### Listeners

AWS resource: `aws_lb_listener`. OCI: `oci_load_balancer_listener` (LB) and
`oci_network_load_balancer_listener` (NLB). The `listeners` input is a map; the
key is the listener name.

| Feature                  | AWS                                  | OCI                                                          | Type | Status   |
| ------------------------ | ------------------------------------ | ------------------------------------------------------------ | ---- | -------- |
| Port                     | `port`                               | `port`                                                       | both | mapped   |
| Protocol                 | `protocol` (HTTP, HTTPS, TCP, TLS, UDP, ...) | LB: `HTTP`, `HTTP2`, `TCP`, `GRPC`, `HTTP3`. NLB: `ANY`, `TCP`, `UDP`, `TCP_AND_UDP`, `L3IP` | both | mapped (differs) |
| TLS on a listener        | protocol `HTTPS` / `TLS` + `certificate_arn` | `ssl_configuration` on an `HTTP` / `HTTP2` / `TCP` listener | LB | mapped (differs) |
| Default action           | `forward.target_group_key`           | `backend_set_key` (= `default_backend_set_name`)             | both | mapped   |
| Extra certificates (SNI) | `additional_certificate_arns`        | one listener per certificate on the same port, each with its own `hostname_keys` | LB | mapped (differs) |
| Cipher suite / TLS policy | `ssl_policy`                        | `ssl_configuration.cipher_suite_name`, `protocols`, `server_order_preference` | LB | mapped |
| Mutual TLS               | `mutual_authentication`              | `ssl_configuration.verify_peer_certificate`, `verify_depth`, `trusted_certificate_authority_ids` | LB | mapped |
| Session resumption       | none                                 | `ssl_configuration.has_session_resumption`                    | LB   | OCI-only |
| Idle timeout             | `idle_timeout` (LB-level)            | LB: `connection_configuration.idle_timeout_in_seconds` per listener. NLB: `tcp_idle_timeout`, `udp_idle_timeout`, `l3ip_idle_timeout` | both | mapped (differs) |
| Proxy protocol to backends | target group `proxy_protocol_v2`   | LB: `connection_configuration.backend_tcp_proxy_protocol_version` / `_options`. NLB: `is_ppv2enabled` | both | mapped   |
| Hostname routing         | listener rule `host_header`          | `hostname_keys` (LB `oci_load_balancer_hostname` objects)    | LB   | mapped (differs) |
| Rule sets on a listener  | listener rules (actions)             | `rule_set_keys`                                               | LB   | mapped (differs) |
| Routing policy           | listener rules (conditions)          | `routing_policy_key`                                          | LB   | mapped (differs) |
| Path routing             | listener rule `path_pattern`         | `path_route_set_key`                                          | LB   | backlog  |
| IP version of listener   | none                                 | NLB: `ip_version`                                             | NLB  | OCI-only |

> **Protocols were verified two ways.** The LB list comes from the live service
> (`oci lb protocol list`), because the SDK types protocol as a free string. The
> NLB list comes from the SDK's `ListenerProtocols` enum. The module validates
> against these lists at plan time, so a typo fails early. HTTPS is not a listener
> protocol on OCI: it is `HTTP` (or `HTTP2`) plus an `ssl_configuration`.

> **Where AWS puts the action, OCI splits it.** An AWS listener rule is
> `conditions` + `actions` in one object. On OCI the *condition and target* live in
> a **routing policy** (`rules[*].condition` expression, `actions[*].backend_set_name`),
> while *header edits, redirects and access control* live in **rule sets**
> (`items[*].action`). A listener points at one routing policy and any number of
> rule sets. See [Routing and rule sets](#routing-and-rule-sets).

### Backend sets and backends (target groups)

AWS resources: `aws_lb_target_group` + `aws_lb_target_group_attachment`. OCI: a
backend set (`oci_load_balancer_backend_set` / `oci_network_load_balancer_backend_set`)
and its backends (`oci_load_balancer_backend` / `oci_network_load_balancer_backend`).
The `backend_sets` map key is the backend set name; each entry has a `backends` map.

| Feature                  | AWS                                   | OCI                                                          | Type | Status   |
| ------------------------ | ------------------------------------- | ------------------------------------------------------------ | ---- | -------- |
| Balancing policy         | `load_balancing_algorithm_type`       | LB: `policy` = `ROUND_ROBIN`, `LEAST_CONNECTIONS`, `IP_HASH`. NLB: `policy` = `TWO_TUPLE`, `THREE_TUPLE`, `FIVE_TUPLE` | both | mapped (differs) |
| Health check             | `health_check`                        | `health_checker` (required, exactly one)                      | both | mapped   |
| Health check protocol    | HTTP / HTTPS / TCP / ...              | LB: `HTTP`, `TCP`. NLB: `HTTP`, `HTTPS`, `TCP`, `UDP`, `DNS`  | both | mapped (differs) |
| Health check thresholds  | `healthy_threshold`, `unhealthy_threshold`, `interval`, `timeout` | `retries`, `interval_in_millis` (sent as `interval_ms` on the LB), `timeout_in_millis` (one retry count, milliseconds) | both | mapped (differs) |
| Expected response        | `matcher`                             | `return_code`, `response_body_regex`                          | both | mapped   |
| Health check path / port | `path`, `port`                        | `url_path`, `port`                                            | both | mapped   |
| DNS health check         | none                                  | NLB: `health_checker.dns` {domain_name, query_type, ...}      | NLB  | OCI-only |
| Request / response probe | none                                  | NLB: `request_data`, `response_data` (TCP / UDP checks)       | NLB  | OCI-only |
| Stickiness               | `stickiness`                          | LB: `lb_cookie_session_persistence_configuration` (LB cookie) or `session_persistence_configuration` (app cookie), mutually exclusive | LB | mapped (differs) |
| TLS to backends          | target group `protocol = HTTPS`       | LB: backend set `ssl_configuration`                           | LB   | mapped (differs) |
| Preserve client IP       | `preserve_client_ip`                  | NLB: backend set `is_preserve_source`                         | NLB  | mapped   |
| Failover behaviour       | `target_failover`                     | NLB: `is_fail_open`, `is_instant_failover_enabled`, `is_instant_failover_tcp_reset_enabled`, `are_operationally_active_backends_preferred` | NLB | mapped (differs) |
| Max connections          | none                                  | LB: `backend_max_connections` (set) and `backends[*].max_connections` | LB | OCI-only |
| Backend address          | `target_id` (instance id, IP, ALB)    | `ip_address` + `port` (LB). `ip_address` or `target_id` (instance OCID) + `port` (NLB) | both | mapped (differs) |
| Backend weight           | none                                  | `weight`                                                      | both | OCI-only |
| Backup / drain / offline | `deregistration_delay` (drain only)   | `backup`, `drain`, `offline` on both types (sent as `is_backup`, `is_drain`, `is_offline` on the NLB) | both | mapped (differs) |
| IP version               | `ip_address_type`                     | NLB: backend set `ip_version` (`IPV4` / `IPV6`)               | NLB  | mapped   |
| Slow start               | `slow_start`                          | none                                                          | both | n/a      |
| Target type              | `target_type` (instance / ip / lambda / alb) | IP only (NLB also instance OCID)                       | both | n/a      |
| Lambda targets           | `attach_lambda_permission` and friends | none                                                         | both | n/a      |
| Load balancing anomaly mitigation | `load_balancing_anomaly_mitigation` | none                                                    | both | n/a      |

> **`certificate_ids` takes one OCID.** The SDK field doc says "Currently only a
> single Id may be passed", so the module rejects a longer list. SNI on OCI is
> several listeners on one port, each with its own certificate and hostnames.

> **Why the module writes backends as separate resources.** The provider has a
> `..._backend_sets_unified` resource for the NLB that embeds the backends in the
> backend set, and the LB backend set exposes the attached backends only as a
> computed read-only set. Separate `..._backend` resources (one per entry in the
> `backends` map) mean adding or draining one backend never touches the others.
> The unified resource is not used.

> **`aws_lb_target_group_attachment` for instances.** AWS attaches by instance id.
> OCI backends are an **IP and port**, so the usual wiring is
> `ip_address = module.instance.private_ip` from
> [`terraform-oci-compute-instance`](https://github.com/terraform-oci-modules/terraform-oci-compute-instance).
> Instance pools join a backend set from the pool resource itself, not from here.

### Routing and rule sets

LB only. AWS `aws_lb_listener_rule` has no single OCI counterpart; it maps to
three objects.

| Feature                     | AWS                                      | OCI                                                      | Status   |
| --------------------------- | ---------------------------------------- | -------------------------------------------------------- | -------- |
| Route by host / path / header / query | `listeners[*].rules[*].conditions` | `routing_policies[*].rules[*].condition` (expression string, language version `V1`) | mapped (differs) |
| Forward to a backend set    | rule action `forward`                    | `routing_policies[*].rules[*].actions[*]` (`FORWARD_TO_BACKENDSET`) | mapped   |
| Weighted forward            | `weighted_forward`                       | none                                                     | n/a      |
| Rewrite host header / URL   | rule `transform` (`host_header_rewrite_config`, `url_rewrite_config`) | none found in the provider schema (redirect only) | n/a      |
| Redirect                    | rule action `redirect`                   | `rule_sets[*].items[*]` action `REDIRECT` + `redirect_uri` | mapped   |
| Fixed response              | rule action `fixed_response`             | none                                                     | n/a      |
| Add / extend / remove request header | none (the module's `transform` only rewrites host header and URL) | rule set actions `ADD_HTTP_REQUEST_HEADER`, `EXTEND_HTTP_REQUEST_HEADER_VALUE`, `REMOVE_HTTP_REQUEST_HEADER` | OCI-only |
| Add / extend / remove response header | none | rule set actions `ADD_HTTP_RESPONSE_HEADER`, `EXTEND_HTTP_RESPONSE_HEADER_VALUE`, `REMOVE_HTTP_RESPONSE_HEADER` | OCI-only |
| Source-IP allow / deny      | `source_ip` condition                    | rule set action `ALLOW` with a `SOURCE_IP_ADDRESS` condition | mapped (differs) |
| HTTP method access control  | `http_request_method` condition          | rule set action `CONTROL_ACCESS_USING_HTTP_METHODS`      | mapped   |
| Per-IP connection limits    | none                                     | rule set action `IP_BASED_MAX_CONNECTIONS`               | OCI-only |
| Large / invalid headers     | `drop_invalid_header_fields` (LB-level)  | rule set action `HTTP_HEADER` (`http_large_header_size_in_kb`, `are_invalid_characters_allowed`) | mapped (differs) |
| Rule priority               | `priority`                               | order of `routing_policies[*].rules` (a list)            | mapped (differs) |

> **Rule set actions were checked against the SDK enum** (`RuleAction`):
> `ADD_HTTP_REQUEST_HEADER`, `EXTEND_HTTP_REQUEST_HEADER_VALUE`,
> `REMOVE_HTTP_REQUEST_HEADER`, `ADD_HTTP_RESPONSE_HEADER`,
> `EXTEND_HTTP_RESPONSE_HEADER_VALUE`, `REMOVE_HTTP_RESPONSE_HEADER`, `ALLOW`,
> `CONTROL_ACCESS_USING_HTTP_METHODS`, `REDIRECT`, `HTTP_HEADER`,
> `IP_BASED_MAX_CONNECTIONS`. The routing-policy condition expression is a free
> string in the API, so the module passes it through and does not try to parse it.

### Certificates

LB only. AWS takes an ACM ARN (`certificate_arn`). OCI offers two sources.

| Feature                   | AWS                          | OCI                                                       | Status   |
| ------------------------- | ---------------------------- | --------------------------------------------------------- | -------- |
| Reference an existing cert | `certificate_arn`           | `ssl_configuration.certificate_ids` (OCI Certificates service OCIDs) | mapped   |
| Upload a cert bundle      | `aws_acm_certificate` (separate) | `certificates` map -> `oci_load_balancer_certificate` (`public_certificate`, `private_key`, `ca_certificate`, `passphrase`) | mapped (differs) |
| Reference a bundle by name | n/a                         | `ssl_configuration.certificate_name`                      | OCI-only |
| Custom cipher suites      | `ssl_policy` (named policies) | `ssl_cipher_suites` map -> `oci_load_balancer_ssl_cipher_suite` | mapped (differs) |
| Issue / manage certificates | ACM (separate)             | OCI Certificates service (separate)                       | out of scope |

> **Inline bundles land in Terraform state.** `private_key` and `passphrase` are
> plain arguments with no write-only variant in the provider, so the module marks
> the whole `certificates` input sensitive and the README says so. The preferred
> path is a certificate from the OCI Certificates service, referenced by OCID, which
> keeps key material out of state entirely. This mirrors the choice made in
> [`terraform-oci-secret`](https://github.com/terraform-oci-modules/terraform-oci-secret).

### Outputs

| AWS output                          | OCI output                                                | Status   |
| ----------------------------------- | --------------------------------------------------------- | -------- |
| `id`, `arn`                         | `id` (the OCID; OCI has no separate ARN)                  | mapped   |
| `arn_suffix`                        | none (CloudWatch dimension; OCI monitoring uses the OCID) | n/a      |
| `dns_name`, `zone_id`               | none (no DNS name). `ip_addresses` / `ip_address_details` instead | n/a / OCI-only |
| `listeners`, `listener_rules`       | `listeners` (curated map), `routing_policies`, `rule_sets`, `hostnames` | mapped   |
| `target_groups`                     | `backend_sets` (curated map)                              | mapped   |
| `security_group_id`, `security_group_arn` | none (module creates no NSG)                        | n/a      |
| `route53_records`                   | none                                                      | n/a      |
| none                                | `load_balancer_type`, `ip_address_details`, `reserved_ip_ids`, `certificate_names`, `ssl_cipher_suites` | OCI-only |

Outputs are curated objects, not raw resource attributes, matching the other
modules in this family. No certificate material is ever output.

## Not applicable to OCI

- **`dns_name`, `zone_id`, `arn_suffix`, `dns_record_client_routing_policy`**: an
  OCI load balancer has no DNS name; CloudWatch dimensions do not exist.
- **`enable_cross_zone_load_balancing`, `enable_zonal_shift`, `desync_mitigation_mode`,
  `enable_xff_client_port`, `xff_header_processing_mode`, `preserve_host_header`,
  `enable_http2`, `client_keep_alive`, `customer_owned_ipv4_pool`, `ipam_pools`,
  `enable_waf_fail_open`, `enable_tls_version_and_cipher_suite_headers`,
  `enforce_security_group_inbound_rules_on_private_link_traffic`,
  `minimum_load_balancer_capacity`** (as LCUs): AWS-specific attributes with no
  OCI argument. HTTP2 is a listener protocol choice, not a toggle.
- **Listener actions `authenticate_cognito`, `authenticate_oidc`, `jwt_validation`,
  `fixed_response`, `weighted_forward`**: no OCI counterpart on either type.
  Authentication belongs in the application or in API Gateway.
- **Target types `lambda` and `alb`, `attach_lambda_permission`, `slow_start`,
  `load_balancing_anomaly_mitigation`, `target_group_health`**: no OCI equivalent.
- **`mutual-auth-alb` trust stores** (`modules/lb_trust_store`): OCI does mutual TLS
  with a CA certificate OCID on the listener, not a trust store object.
- **`putin_khuylo`**: not an infrastructure input.

## Out of scope

OCI supports these. This module does not manage them, because each belongs to a
different service and a different module in the roadmap.

- **Network security groups and rules** (`create_security_group`,
  `security_group_ingress_rules`, `security_group_egress_rules`): the module takes
  `network_security_group_ids`. A standalone NSG module is a Tier 2 roadmap item.
  Until then the NSG comes from the caller or from
  [`terraform-oci-vcn`](https://github.com/terraform-oci-modules/terraform-oci-vcn).
- **DNS records** (`route53_records`): a future `terraform-oci-dns` module. Use the
  `ip_addresses` output.
- **Web Application Firewall** (`associate_web_acl`, `web_acl_arn`): OCI WAF
  attaches a policy *to* a load balancer from the WAF side. A future WAF module.
- **Access and health-check logs** (`access_logs`, `connection_logs`,
  `health_check_logs`): OCI emits these through the Logging service
  (`oci_logging_log`) with the load balancer as the source. Belongs with a logging
  module; see the backlog.
- **Certificate issuance and rotation**: OCI Certificates service, a future
  `terraform-oci-certificates` module.

The provider also ships two duplicate resource names, `oci_load_balancer` (same
schema as `oci_load_balancer_load_balancer`) and `oci_load_balancer_backendset`
(same as `oci_load_balancer_backend_set`). The module uses the canonical names
only.

## Not yet implemented

Provider-supported, deliberately left out of v0.1.0.

- **Path route sets** (`oci_load_balancer_path_route_set`): routing policies cover
  path matching through the condition language. Add only on demand.
- **`security_attributes` (ZPR)** on the load balancer: needs ZPR enabled in the
  tenancy, so it cannot be live-checked on a default tenancy. The OKE module
  already exposes it; same shape to follow.
- **Logging wiring** (`oci_logging_log` for access / error logs) as an opt-in.
- **Network Load Balancer `..._backend_sets_unified`**: see the note above on why
  it is skipped.
- **Dynamic backend weights** (`health_checker.default_weight`,
  `health_checker.is_dynamic_backend_weight_enabled` on the load balancer backend
  set): added in provider 9.14.0 (2026-11-17). Exposing them raises the provider
  floor from 7.7.0 to 9.14.0, so they are planned for 0.2.0.
- **ICMP ping response** (`oci_load_balancer_load_balancer_icmp_config`, and the
  read-only `icmp_config` / `reserved_ip_addresses` attributes on the load
  balancer): added in provider 9.16.0 (2026-12-09), lets the load balancer answer
  ping based on backend set health. Planned for 0.2.0 with the dynamic weights,
  raising the floor to 9.16.0.

## Design decisions (confirmed 2026-11-11)

1. **One module, `load_balancer_type` switch.** The same `listeners` and
   `backend_sets` maps serve both types. An input that only exists on the other
   type fails the plan with a precondition that names it, instead of being
   ignored.
2. **Backends as separate resources**, one per entry of `backends`, never the
   unified NLB resource.
3. **Map key = OCI name** for listeners, backend sets, rule sets, routing
   policies, hostnames, certificates and cipher suites, validated to letters,
   digits, dash and underscore (the character set the SDK states for backend set
   and certificate names). Cross references use keys (`backend_set_key`,
   `hostname_keys`, `rule_set_keys`, `routing_policy_key`, `certificate_key`),
   never raw names, as AWS uses `target_group_key`. Two exceptions, both because
   OCI owns the name: a backend's key is a Terraform key only (OCI names a
   backend after its address and port), and `cipher_suite_name` takes the OCI
   name, since it can be a predefined suite as well as one from
   `ssl_cipher_suites`.
4. **Certificates both ways**: OCI Certificates service OCIDs preferred, inline
   bundle supported, marked sensitive and documented as landing in state.
5. **No NSG, DNS, WAF or logging resources in this module.** Inputs and outputs
   only, so the composed stack stays explicit.
6. **Provider floor `>= 7.7.0`, Terraform floor `>= 1.7`.** The floor is the
   release that added the newest argument the module sends
   (`oci_load_balancer_load_balancer.ipv6subnet_cidr`), checked with schema dumps
   of 7.6.0 (absent) and 7.7.0 (present, along with every other argument used).
   Validations reference only their own variable (Terraform 1.7 has no
   cross-variable validation); cross-input rules are preconditions.
7. **Tests are mock-only**, as in every sibling, plus one manual live
   apply/destroy of the `simple` and `network` examples before release, only with
   an explicit go-ahead.

## Sources checked

Facts above come from: provider schema dumps of `oracle/oci` 9.16.0, 9.14.0, 9.12.1,
7.7.0 and 7.6.0 (argument names, requiredness, block cardinality, the provider floor), the
OCI Go SDK (enum values and field documentation: rule actions, rule condition
attributes, path match operators, routing action `FORWARD_TO_BACKENDSET`, NLB
protocols / policies / health check protocols / IP versions, TLS protocols,
server order preference, proxy protocol options, redirect response codes, the
flexible shape's 10-8000 Mbps range, the single `certificate_ids` entry), Oracle's
routing policy language reference (`eq`, `sw`, `ew` and `(i '...')`), and
read-only CLI calls against the live service (`oci lb policy list`,
`oci lb protocol list`, shape list). AWS side is read from
`terraform-aws-modules/alb` v10.5.1, unchanged as of 2026-12-12.
