# ADR-MB-028: Only widely adopted operators as cluster dependencies

## Status

Accepted

## Context

MijnBureau already depends on several Kubernetes operators: CloudNativePG (ADR-MB-015),
External Secrets Operator, cert-manager, Envoy Gateway, the k6-operator (ADR-MB-013) and
the grafana-operator (ADR-MB-024). Each one installs cluster-scoped controllers and CRDs
that outlive a Helm release and affect every tenant of the cluster.

There is no rule yet for deciding whether a new operator may be added. That gap matters
because an operator is not a normal library dependency:

- It runs with cluster-wide permissions and watches resources across namespaces.
- Its CRDs are part of the cluster API; upgrading or removing them is a migration, not a
  version bump.
- An abandoned operator leaves applications on an unsupported API, and a licence or
  distribution change can remove the images or charts the suite depends on, as happened
  with MinIO (ADR-MB-027).

Small, single-maintainer operators can be technically attractive, but they shift the
support, security-response and upgrade burden onto every MijnBureau installation. That is
not a burden a template repository used by unknown installs can carry by default.

## Decision

MijnBureau integrates a Kubernetes operator only when it is widely adopted **and** passes
the operational criteria below. Popularity alone is not sufficient, but an operator that
fails the adoption tests is not accepted without an explicit ADR exception.

An operator qualifies when all of the following hold:

- **Governance.** It is a CNCF project, hosted by a comparable foundation, or vendor-backed
  with a public support policy and maintainers from more than one organisation.
- **Adoption.** It is used in production by parties outside the vendor, and is either
  shipped by a major Kubernetes distribution or cloud provider or documented as a
  dependency of an established platform. A single-vendor or proof-of-concept project does
  not qualify.
- **Maintenance.** It published a release in the last six months, maintains supported
  release branches, and has a public security policy with a CVE response process.
- **Supply chain.** Images are published with digests or signatures and an SBOM, under an
  OSI-approved licence that does not depend on a single commercial entity. A recent
  licence or distribution change, or a move to a paid-only distribution, disqualifies it
  until the impact is assessed.
- **API stability.** CRDs are versioned, have a documented conversion and upgrade path, and
  the operator documents uninstall and data-retention behaviour.
- **Functional fit.** The capability is not already covered by plain Kubernetes resources
  or by an operator the suite already depends on. If a Deployment, StatefulSet or Job
  solves the problem, no operator is introduced.

Further rules:

- Operators are installed and upgraded by the platform team, cluster-wide, before
  `helmfile apply`. Application charts do not install CRDs or cluster-scoped controllers.
- The version that MijnBureau supports is documented, and an operator upgrade is tested in
  the demo environment before production installations are expected to follow.
- An operator that stops meeting the criteria, or a capability that no qualifying operator
  covers, is handled through ADR-MB-026: record the missing capability, the evaluated
  alternatives and the exit path. Exceptions are time-bound and reviewed.
- The operator list and the criteria are reviewed at least once per Kubernetes minor
  upgrade.

## Alternatives considered

- **Allow any operator that solves the problem.** Rejected: it optimises for a single
  feature and externalises maintenance, security response and licence risk to every
  installation.
- **Use no operators at all.** Rejected: database failover, certificate issuance, secret
  synchronisation and Gateway API reconciliation are proven operator domains. Replacing
  them with hand-written controllers would add more code, not less.
- **Vendor-supported operators only.** Rejected: it would exclude community projects that
  are the reference implementation for their domain, such as CloudNativePG and External
  Secrets Operator.
- **Popularity as the only criterion.** Rejected: a popular operator can still be
  abandoned, change licence or ship unstable CRDs. Adoption is a necessary filter, not a
  substitute for the security and API review above.

## Consequences

**Pros:**

- ✅ New cluster-wide dependencies have a predictable support and upgrade story.
- ✅ The operator surface stays small, which limits CVE exposure and cluster permissions.
- ✅ Licence and distribution changes are caught before an installation depends on them.
- ✅ The rule gives reviewers an objective basis to decline a niche operator.

**Cons:**

- ❌ Niche or very new operators are excluded even when they fit a feature well; the
  fallback is a larger in-house implementation or a missing capability.
- ❌ Widely adopted operators can lag behind upstream releases. PostgreSQL major upgrades,
  for example, wait for CloudNativePG support rather than for the PostgreSQL release.
- ❌ Popularity is partly judgement; the criteria still need a reviewer to assess evidence.
- ❌ Exceptions add ADRs and a periodic review obligation.

## Review when

- A required capability has no operator that meets the criteria, or an accepted operator
  loses foundation or vendor support, changes licence or distribution model, or stops
  publishing releases.
- A Kubernetes minor upgrade deprecates a CRD API used by an accepted operator.
