---
sidebar_position: 90
---

# Manifest policies

Manifest policies are enforced in CI with [Conftest](https://www.conftest.dev/)
and [Rego](https://www.openpolicyagent.org/docs/latest/policy-language/), per
[ADR-MB-007](../architecture/adr/adr-mb-007.md). They run against the rendered
manifests of every environment, before anything reaches a cluster.

Rules live in `policy/`. Each rule directory under `tests/policy-fixtures/`
holds a `pass.yaml` and a `fail.yaml` fixture that `./scripts/policy-tests.sh`
uses to prove the rule fires.

## Rules

| Rule file                       | Checks                                                                                                                              | Level       | Source                                       |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- | ----------- | -------------------------------------------- |
| `policy/containers.rego`        | No root user, no privileged containers, no privilege escalation, no hostPath/hostNetwork, custom service account, image tag present | deny        | MijnBureau                                   |
| `policy/image.rego`             | `imagePullPolicy: Always` for every container and initContainer                                                                     | deny        | MijnBureau                                   |
| `policy/image-digest.rego`      | No `:latest`; recommend `@sha256` digest pinning                                                                                    | deny / warn | MijnBureau                                   |
| `policy/labels.rego`            | Minimum `app.kubernetes.io/*` labels, label format and consistency                                                                  | deny / warn | MijnBureau                                   |
| `policy/namespace.rego`         | Every namespaced resource sets `metadata.namespace`; cluster-scoped kinds are exempt                                                | deny        | MijnBureau                                   |
| `policy/netpol-namespaces.rego` | NetworkPolicy peers that select whole namespaces without a podSelector                                                              | warn        | MijnBureau                                   |
| `policy/pod-security.rego`      | Seccomp profile, `capabilities.drop: ALL`, no host ports                                                                            | warn / deny | openDesk `pod-security-restricted`           |
| `policy/hardening.rego`         | Read-only root filesystem, non-root group (container or pod level)                                                                  | warn        | openDesk `require-hardened-securitycontext`  |
| `policy/probes.rego`            | Liveness and readiness probes on long-running workloads                                                                             | warn        | openDesk `require-health-and-liveness-check` |
| `policy/resources.rego`         | `requests.cpu`, `requests.memory`, `limits.memory` once a container sets any resources; containers with no resources warn           | deny / warn | openDesk `require-requests-limits`           |
| `policy/registry.rego`          | Explicit image registry; registry allowlist                                                                                         | deny / warn | openDesk `template-image-registries`         |

`deny` fails the pipeline. `warn` reports a violation without failing it; rules
are promoted from `warn` to `deny` once the charts comply.

## openDesk Kyverno policies

The [openDesk deployment repository](https://gitlab.opencode.de/bmi/opendesk/deployment/opendesk/-/tree/develop/.kyverno)
ships Kyverno `ClusterPolicy` objects. The rules that add value here are ported
to Rego rather than deploying Kyverno as an admission controller:

| openDesk policy                                                                          | MijnBureau equivalent                                                                                                     |
| ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| `pod-security-restricted`                                                                | `policy/pod-security.rego` + existing container rules                                                                     |
| `require-hardened-securitycontext`                                                       | `policy/hardening.rego`                                                                                                   |
| `require-health-and-liveness-check`                                                      | `policy/probes.rego`                                                                                                      |
| `require-requests-limits`                                                                | `policy/resources.rego`                                                                                                   |
| `template-image-registries`                                                              | `policy/registry.rego`                                                                                                    |
| `disallow-default-serviceaccount`                                                        | `policy/containers.rego` (stricter: a custom account is required)                                                         |
| `disallow-latest-tag`, `require-digest`                                                  | `policy/image-digest.rego`                                                                                                |
| `require-imagepullpolicy`                                                                | `policy/image.rego` (stricter: `Always` everywhere)                                                                       |
| `template-ingress`, `template-replicas`, `template-storage`, `template-imagepullsecrets` | Not ported. These assert openDesk Helmfile placeholder values (`kyverno`, `kyverno-test`, `42`), not workload properties. |

One gap remains: Kyverno's `pod-security-restricted` delegates to the upstream
Pod Security Admission library, which Rego cannot call. `policy/pod-security.rego`
covers the checks that matter for this repository, but it is not a byte-for-byte
equivalent and does not track upstream Kubernetes PSS versions automatically.

## Known warnings

These render clean but are reported by the `warn` rules today. They are the
promotion backlog:

- 32 containers without an explicit seccomp profile (`policy/pod-security.rego`)
- containers without any resource requests or limits (`policy/resources.rego`).
  The demo environment renders with `global.resourcesPreset: "none"` on
  purpose, so absent resources warn there instead of failing the render.
  Partially configured resources are denied.
- 4 LaSuite malware-analysis CronJobs with `resources: {}` (`policy/resources.rego`)
- liveness/readiness probes missing on worker and sidecar containers such as
  `calendars-worker`, `messages-worker`, `docs-celery-worker`,
  `meet-celery-backend` and `clamav` (`policy/probes.rego`)
- the `element-web` init container `inject-bureaublad-button` has no read-only
  root filesystem, no dropped capabilities and no non-root group
  (`policy/hardening.rego`, `policy/pod-security.rego`)

Containers that legitimately cannot expose probes opt out per workload with the
pod template annotation:

```yaml
spec:
  template:
    metadata:
      annotations:
        policies.mijnbureau.nl/skip-probe-check: "true"
```

## Registry allowlist

`policy/registry.rego` allows the public registries MijnBureau uses. An operator
running an internal mirror or cache adds that registry to the
`allowed_registries` set in the same file; registry knowledge is not part of the
environment values.

## Adding a rule

1. Add `policy/<rule>.rego` and document the level in the header comment.
2. Add `tests/policy-fixtures/<rule>/pass.yaml` and `fail.yaml`.
3. Run `./scripts/policy-tests.sh`, then the full checklist from `AGENTS.md`.
