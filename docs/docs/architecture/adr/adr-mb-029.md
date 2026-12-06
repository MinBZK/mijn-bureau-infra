# ADR-MB-029: Helm chart distribution and versioning

## Status

Accepted (amends ADR-MB-023 for chart delivery; keeps ADR-MB-008 and ADR-MB-019 in force)

## Context

The charts in `helmfile/apps/<app>/charts/<chart>` are the product this repository
ships, but they only exist in the repository. Helmfile references them by relative
path, so every install renders whatever the checked-out commit contains:

- There is no chart version an operator can pin.
- A chart cannot be validated, signed or archived independently from the repository.
- The release archive ships the chart sources, so two installs on different commits can
  run different charts under the same release tag.
- The air-gapped procedure has no chart bundle to mirror next to the container images.

Some charts are vendored from upstream projects (`keycloakx`, `valkey`) and carry the
upstream chart version, which makes our patched artifact indistinguishable from the
upstream one.

## Decision

We will publish the charts as versioned OCI artifacts and consume them by version.

- Chart sources stay in this repository. A chart is still reviewed, policy-tested and
  rendered from the working tree before it is published.
- Published location: `oci://ghcr.io/minbzk/charts/<chart>`, tag = chart version.
- Every chart uses its own SemVer in `Chart.yaml`. `appVersion` continues to track the
  upstream application version. Charts vendored from an upstream chart record the
  upstream project and version in `mijnbureau.nl/upstream-chart` and
  `mijnbureau.nl/upstream-version` annotations, and use a MijnBureau version sequence.
- `helmfile/environments/default/chart-versions.yaml` is the single pin map. The
  environment supplies `charts.registry`, and the child helmfiles render either
  `oci://.../<chart>` with the pinned version or the local chart path.
- `CHARTS_SOURCE=oci` is the default. `CHARTS_SOURCE=local` renders the working tree and
  is used by pull request CI, the test scripts, offline development, and installs that
  need to patch a chart.
- `scripts/publish_charts.sh` packages and pushes changed charts on `main`, signs them
  with cosign, and refuses to overwrite an existing version unless forced. Changing a
  published chart therefore requires a version bump.
- `scripts/check_chart_versions.sh` runs on pull requests and requires a version bump for
  every changed chart, a matching pin, and a regenerated `values.schema.json`.
- The library chart `common` is not published separately. It is vendored into each chart
  package so a published chart is self-contained.
- `scripts/bundle_charts.sh` downloads the exact pinned chart set for a release. The
  release workflow publishes it as a signed `charts-<tag>.tar.gz` next to the existing
  `helmfile-<tag>.tar.gz`.
- Operators can point `CHARTS_REGISTRY` at an internal mirror and override individual
  versions in their environment. No install-specific registry is hardcoded.

## Consequences

**Pros:**

- ✅ Operators pin and upgrade chart versions deliberately instead of following a branch.
- ✅ A release identifies the exact charts and images it was tested with.
- ✅ Chart artifacts are signed, and the air-gapped bundle contains the same charts.
- ✅ Downstream installs can mirror the registry or use `CHARTS_SOURCE=local`.

**Cons:**

- ❌ Publishing adds CI and version-bump discipline.
- ❌ Rendering from a fresh checkout needs registry access unless the local source is used.
- ❌ A `common` update requires republishing every chart that vendors it.
- ❌ GHCR tags are not immutable by itself; the publish script enforces immutability.
