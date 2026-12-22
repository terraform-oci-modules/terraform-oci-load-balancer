# Testing

The automated suite runs against a **mocked OCI provider**: no credentials, no
real resources, no cost, safe to run anytime. Mocks check the module's logic
(input mapping, key resolution, guards), not OCI's behaviour, so a real
apply/destroy cycle is run by hand before a release (see below).

Always run test files by name. Never run a bare `terraform test`.

CI (`.github/workflows/test.yml`) runs every test file that declares a
`mock_provider` on each pull request and push to `main`, three times: with the
lowest Terraform version `versions.tf` allows, the latest Terraform, and the
latest OpenTofu.

```bash
terraform init
terraform test -filter=tests/unit_mappings.tftest.hcl
terraform test -filter=tests/simple.tftest.hcl
terraform test -filter=tests/network.tftest.hcl
terraform test -filter=tests/complete.tftest.hcl
terraform test -filter=tests/tls-inline.tftest.hcl
```

## What is covered

| File | Against | Checks |
| --- | --- | --- |
| `tests/unit_mappings.tftest.hcl` | the module root | both types: settings pass-through, the `flexible` shape and its 10 / 10 default, map key = OCI name, key resolution for backend sets, hostnames, rule sets, routing policies and certificates, backends flattened to `<set>/<backend>`, field renames (`interval_in_millis`, `backup` / `drain` / `offline`), rule set items, tags, timeouts on child resources, `create = false`; a reject case for every `validation` rule and every precondition (wrong-type inputs, per-type protocols and policies, unknown keys) |
| `tests/simple.tftest.hcl` | `examples/simple` | one listener, one backend set, one backend |
| `tests/network.tftest.hcl` | `examples/network` | a TCP network load balancer with two backends |
| `tests/complete.tftest.hcl` | `examples/complete` | listeners, backend sets, hostnames, rule sets and routing policy all created |
| `tests/tls-inline.tftest.hcl` | `examples/tls-inline` | a certificate bundle uploaded and referenced by key (the `tls` provider runs for real, locally) |

The example tests set `mock_resource` defaults for `oci_core_subnet` and
`oci_core_public_ip` IDs, so the module's OCID validations accept them.

## Running a real apply by hand

Only with an explicit go-ahead. A load balancer is deleted immediately on
destroy (no scheduled deletion), but it bills while it exists.

```bash
cd examples/simple            # or examples/network
export TF_VAR_compartment_id="ocid1.compartment.oc1..aaaa"
terraform init
terraform apply

# Idempotency: a second plan right after apply must show no changes.
terraform plan -detailed-exitcode   # exit 0 = no changes, 2 = drift (a bug)

# Review what will be deleted before deleting it.
terraform plan -destroy
terraform destroy
```

Watch for during a live run:

- **Drift on the second plan.** Several arguments are Optional + Computed in the
  provider (`hostname_names`, `rule_set_names`, `drain`, `weight`, ...). Exit
  code 2 on the idempotency plan means the module sends a value OCI rewrites.
- **409 Conflict.** Children of one load balancer are created in parallel. If
  OCI rejects one with a conflict, note which resources clashed: the module
  would then need explicit ordering between them.

## Last live run

2026-11-20, provider `oracle/oci` 9.14.0, us-ashburn-1: `examples/simple` (9
resources) and `examples/network` (10 resources) applied cleanly, the
idempotency plan exited 0 for both, and both destroyed cleanly with nothing
left in the compartment. No 409 conflicts between parallel child creates.

Same day, `examples/tls-inline` (12 resources): the first apply failed on the
HTTPS listener with `400-InvalidParameter ... Certificate bundle "self-signed"
has empty CA certificate. CA certificate is required for client validation`.
The provider defaults `verify_peer_certificate` to `true` in its source (not
visible in the schema dump, so mocks cannot see it). The module now sends
`false` unless the caller sets it or passes `trusted_certificate_authority_ids`.
After the fix the listener created, the idempotency plan exited 0, and the
destroy was clean. Every other provider-side `Default:` of the resources this
module uses was checked against the 9.14.0 source: none causes a problem.

Re-run after the examples gained a public security list (13 resources): clean
apply, idempotency exit 0, and a TLS handshake on 443 served the self-signed
certificate over TLS 1.2 with no client certificate requested; a TLS 1.3
attempt was refused, as `protocols = ["TLSv1.2"]` asks. HTTP returned 502
(the backend IP has nothing behind it). Destroy clean, compartment empty.

2026-12-13, `examples/complete` (26 resources), run from a scratch copy whose
only change was an inline self-signed bundle instead of `certificate_ids` (no
Certificates service certificate was available). Two bugs found:

- OCI requires rule set, routing policy and routing rule names to match
  `^[a-zA-Z_][a-zA-Z_0-9]*$` (`400-InvalidParameter, name must match ...`).
  The SDK documents no pattern. The module allowed dashes, and the example used
  `https-redirect`. Probes on the same load balancer showed dashes are accepted
  in hostname and listener names (backend set and certificate names allow them
  per the SDK). The module now validates both rules at plan time.
- OCI rejects a backend set with a secure stickiness cookie behind a plain HTTP
  listener (`Backend set web with secure cookie flag enabled is associated with
  a non HTTPS or a non gRPC listener`). The example's port 80 redirect listener
  pointed at `web`. The module now checks this at plan time; the example uses
  `api` there.

After the fixes everything created, the idempotency plan exited 0, and the
listeners behaved as configured: 301 from port 80 keeping path and query,
HTTP/2 on 443, `Strict-Transport-Security` and `X-Content-Type-Options` added,
`Server` removed, `X-Request-Id` present, reserved public IP in use. Destroy
clean (28 resources with the probes), compartment empty including reserved IPs.
The `certificate_ids` path itself has not run live.

2026-12-22, `examples/complete` with dynamic backend weights and
`icmp_backend_set_key` (provider 10.0.0, 27 resources, same inline certificate
change in a scratch copy): clean apply, idempotency exit 0, and the API returned
the configured values. Switching the ping backend set and removing it worked in
place. One bug found: removing `is_dynamic_backend_weight_enabled` left dynamic
weights on with a clean plan, because the provider keeps the old value of an unset
argument. The module now sends OCI's defaults (`false`, weight 1). Re-tested live:
removing either input resets it. Destroy clean, compartment empty.

Same day, a scratch configuration with real backends (one VM serving two ports,
`ROUND_ROBIN`, `default_weight = 10`, 13 resources, provider 10.0.0). Clean
apply, idempotency exit 0. Responses out of 300 requests per case:

| `X-Dynamic-Backend-Weight` of a / b | a | b |
| --- | --- | --- |
| 90 / 10 | 255 | 45 |
| 10 / 90 | 46 | 254 |
| missing / 90 | 32 | 268 |
| missing / 10 | 152 | 148 |
| `abc` / 90 | 47 | 253 |
| `abc` / 10 | 152 | 148 |
| 0 / 10 | 0 | 300 |
| 150 / 10 | 146 | 154 |

So a missing, non-numeric or out-of-range header falls back to `default_weight`,
and 0 stops traffic to that backend. With `icmp_backend_set_key` set, ping was
answered while the backend set was healthy, stopped when every backend failed its
check, and came back after recovery. Removing the ping backend set and its
listener while pointing `icmp_backend_set_key` at another set failed in a single
apply (`400-InvalidParameter, icmpPingResponseBackendSetNames contains backend set
'web' that must be reachable ...`), after the backends of the old set were
deleted. The two applies described in the README work. Destroy clean.

The mock suite also passes at the floor, Terraform 1.7.5 with `oracle/oci`
9.16.0. Run it there before a release: Terraform 1.7 does not short-circuit `||`
and `&&`, so an expression like `x == null || contains(list, x)` fails on 1.7
while passing on current versions. CI covers the minimum Terraform version, but
with the latest provider.

## Notes

- The backend IPs in the examples do not need to exist. OCI creates the
  backends and reports them unhealthy.
- `examples/complete` needs a real certificate from the OCI Certificates
  service (`TF_VAR_certificate_id`) and is not part of the live cycle.
