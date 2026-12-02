# ADR-MB-007: manifest tests

## Status

Accepted

## Context

As our Kubernetes infrastructure grows, we need to ensure that all deployed manifests adhere to our policies and security standards.

Without automated policy validation, we risk:

- Security vulnerabilities in production
- Non-compliant resources that are hard to manage
- Inconsistent labeling and metadata
- Resource sprawl and cost issues

## Decision

We will use **Conftest** for Kubernetes manifest policy testing, with policies written in **Rego** (Open Policy Agent language).

### Alternatives Considered

| Tool           | Pros                                                                                                          | Cons                                                                                   | Decision        |
| -------------- | ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- | --------------- |
| **Conftest**   | - Simple CLI integration<br/>- Rego policy language<br/>- Flexible input formats<br/>- Good CI/CD integration | - Smaller community<br/>- Fewer pre-built policies                                     | ✅ **Selected** |
| **Kyverno**    | - Kubernetes-native<br/>- YAML-based policies<br/>- Larger community<br/>- More examples available            | - More complex setup<br/>- Kubernetes-specific only<br/>- More verbose policy syntax   | ❌ Not selected |
| **Gatekeeper** | - Kubernetes admission controller<br/>- Runtime enforcement<br/>- OPA integration                             | - Complex setup<br/>- Requires cluster deployment<br/>- Overhead for simple validation | ❌ Not selected |
| **Polaris**    | - Good dashboard<br/>- Pre-built policies<br/>- Easy to start                                                 | - Limited customization<br/>- No custom policy language                                | ❌ Not selected |

## Consequences

**Pros:**

- ✅ **Developer Experience**: Simple CLI tool that integrates well with existing workflows
- ✅ **Flexibility**: Rego allows complex policy logic and custom validation rules
- ✅ **CI/CD Integration**: Easy to integrate into GitHub Actions and other CI systems
- ✅ **Multi-format Support**: Works with YAML, JSON, and other structured data formats
- ✅ **Offline Testing**: Can validate manifests without requiring a Kubernetes cluster
- ✅ **Extensibility**: Easy to add new policies as requirements evolve

**Cons:**

- ❌ **Learning Curve**: Team needs to learn Rego syntax for policy development
- ❌ **Community Size**: Smaller community compared to Kyverno, fewer examples available
- ❌ **Documentation**: Less comprehensive documentation and tutorials
- ❌ **Runtime Enforcement**: No built-in runtime policy enforcement (validation only)

## Update: openDesk Kyverno policies

The openDesk deployment repository ships a `.kyverno/policies` set. We
reviewed it and ported the policies that add value here to Rego instead of
running Kyverno as an admission controller, keeping this decision intact:

- `pod-security-restricted` -> `policy/pod-security.rego` (seccomp profile,
  dropped capabilities, host ports) plus the existing checks in
  `policy/containers.rego` and `policy/hardening.rego`
- `require-hardened-securitycontext` -> `policy/hardening.rego`
  (read-only root filesystem, non-root group)
- `require-health-and-liveness-check` -> `policy/probes.rego`
- `require-requests-limits` -> `policy/resources.rego`
- `template-image-registries` -> `policy/registry.rego` (explicit registry
  and registry allowlist)

Not ported because the existing rules are stricter or the policy is
openDesk-specific: `disallow-default-serviceaccount`, `disallow-latest-tag`,
`require-tag-and-digest`, `require-imagepullpolicy`, and the `template-*`
policies that assert openDesk Helmfile placeholders (`kyverno`,
`kyverno-test`, `42`) rather than real workload properties.

New rules start at `warn` where the current charts do not comply yet and are
promoted to `deny` in a separate change. See
[the policy matrix](../../security/policies.md) for the full overview.
