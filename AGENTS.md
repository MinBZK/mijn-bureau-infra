# AGENTS

This file tells coding agents how to run, test, and validate this repository.

## This is a template repository

This repository is the **upstream template** that other organisations
use to install MijnBureau on their own cluster. It ships `helmfile/environments/`
with `default`, plus the `demo` and `production` examples. Downstream operators
add their own environment directory (values, secrets, cluster-specific settings)
and keep this repository as their base.

Treat every change as a change to a product used by unknown installs:

- **Never hardcode install-specific values**
- **Many other installs use this repo as a basis.**
- **New behaviour must be opt-in**
- **Validate generically**
- **Documentation is part of the deliverable.**

## Scope

You work in an infrastructure repository that uses Helmfile, Conftest, and Docusaurus.

Main areas:

- `helmfile/`: deployment definitions and environments.
- `policy/`: shared Rego policy rules.
- `tests/`: test environments and test-specific Rego policies.
- `docs/`: Docusaurus documentation site.

## Prerequisites

Install these tools before you run commands:

- `helm`
- `helmfile`
- `conftest`
- `prettier` (3.10.1; `./scripts/format.sh` refuses other versions because their output differs)
- `gitlint`
- `yarn` (for docs)

Optional for local secret handling:

- `sops`

## Quick Start

From repository root, run:

```bash
./scripts/lint.sh
./scripts/test.sh
```

These commands validate Helmfile configuration and policy behavior.

## Common Commands

Use these scripts from repository root:

```bash
./scripts/format.sh                 # Format files with Prettier
./scripts/check_chart_versions.sh   # Chart version bump, pin and schema checks
./scripts/lint.sh                   # Run gitlint and helmfile lint
./scripts/policy.sh                 # Render + run conftest policies
./scripts/policy-tests.sh           # Fixture-based unit tests for policy/*.rego
./scripts/test.sh                   # Run full test matrix from tests/*.yaml
./scripts/publish_charts.sh --all --dry-run   # Show what a chart publish would do
./scripts/bundle_charts.sh <dir>    # Download the pinned chart versions
```

Useful options:

```bash
./scripts/test.sh -e demo -s "$SOPS_AGE_KEY"
./scripts/policy.sh -e default
```

Notes:

- `./scripts/test.sh` sets `MIJNBUREAU_MASTER_PASSWORD=test` internally.
- `./scripts/test.sh` accepts `-s` to set `SOPS_AGE_KEY` for decryption.
- `./scripts/policy.sh` reads `/run/secrets/mijnbureau-master-password` when available.
- `./scripts/lint.sh`, `./scripts/policy.sh` and `./scripts/test.sh` render charts from the
  working tree (`CHARTS_SOURCE=local`). Set `CHARTS_SOURCE=oci` to test the pinned,
  published charts instead.

## Render Manifests Directly

Use Helmfile directly when you need fast rendering checks:

```bash
helmfile template
helmfile -e demo template
```

Charts are pulled from `oci://ghcr.io/minbzk/charts` by default. While working on a chart
in this repository, render the working tree instead:

```bash
CHARTS_SOURCE=local helmfile template
CHARTS_SOURCE=local helmfile -e demo template
```

## Documentation Site

The docs site lives in `docs/` and uses Docusaurus.

```bash
cd docs
yarn
yarn start
```

Build static docs:

```bash
cd docs
yarn build
```

## VS Code Tasks

If you run tasks from VS Code, use:

- `format`
- `lint`
- `generate`
- `policy`
- `test`

## Agent Workflow

**Mandatory checklist — run ALL of these before reporting a change as done, in this order. Never skip them, never leave them to a later step, and never report "done" while any of them failed or was not run. The CI pipeline (`ci.yaml`) runs the equivalent checks on every push/PR, so skipping these locally means the change fails in CI.**

```bash
./scripts/format.sh               # Prettier over the repo; must produce no git diff afterwards
./scripts/check_chart_versions.sh # chart bumps, pins and values.schema.json
./scripts/lint.sh                 # gitlint + helmfile lint
pre-commit run --all-files        # pre-commit hooks: gitleaks, YAML/JSON checks, script file modes
./scripts/test.sh                 # full Conftest policy matrix against tests/*.yaml
./scripts/policy.sh               # policy/ Rego rules against the rendered default environment
./scripts/policy-tests.sh         # pass/fail fixtures for every rule in policy/
```

Notes:

- `./scripts/test.sh` sets `MIJNBUREAU_MASTER_PASSWORD=test` internally. Rendering outside test.sh requires `MIJNBUREAU_MASTER_PASSWORD` to be set explicitly (there is no default).
- `pre-commit run --all-files` requires `pre-commit` and the hook environments (installed on first run). `./scripts/format.sh` must run before it so Prettier and the pre-commit fixers do not fight over the same files.
- `./scripts/policy.sh` accepts `-e` to select the environment. For secrets decryption use `./scripts/test.sh -s "$SOPS_AGE_KEY"`.
- `./scripts/policy-tests.sh` runs every rule in `policy/` against the `pass.yaml`/`fail.yaml` fixtures in `tests/policy-fixtures/<rule>/`. Add a fixture pair when you add a rule; a rule without fixtures is not covered.
- If you change anything under `helmfile/`, also render every environment before reporting done:
  `MIJNBUREAU_MASTER_PASSWORD=test CHARTS_SOURCE=local helmfile -e demo template`, `-e production template`, and `helmfile template` (default env). CI validates these via kubeconform and Conftest on the rendered manifests. The `charts-publish` workflow renders the pinned OCI versions after publishing.
- If you change a chart, bump its `version:` in `Chart.yaml`, update the matching entry in
  `helmfile/environments/default/chart-versions.yaml`, and let `charts-publish` publish it.
  Published versions are immutable; never overwrite one.
- If you change a chart's `values.yaml`, run `./scripts/generate_schemas.sh` and commit the regenerated `values.schema.json` files.

When you change docs files:

1. Run `cd docs && yarn` if dependencies are missing.
2. Run `cd docs && yarn start` for local verification.
3. Run `cd docs && yarn build` before finalizing changes.

## Network isolation baseline

When `cluster.networkPolicy.defaultDeny.enabled` is true (default), every
enabled app with `application.<app>.namespace` set gets a
`default-deny-ingress` NetworkPolicy from the `defaultdeny` release
(`helmfile/apps/common/charts/defaultdeny`), allowing same-namespace traffic
only. Routing into apps over Ingress/Gateway/LB depends on the chart's own
NetworkPolicy (`allowExternal`, `ingressNSMatchLabels`) — chart-provided
NetworkPolicies rely on namespaces carrying the `kubernetes.io/metadata.name`
label (set by standard K8s / Fundament). The conftest policy
`policy/netpol-namespaces.rego` warns when a NetworkPolicy selects a whole
namespace without narrowing to pods.

When `cluster.networkPolicy.defaultDeny.egress.enabled` is true (default),
every covered namespace additionally gets a `default-deny-egress`
NetworkPolicy allowing only same-namespace pods, cluster DNS, TCP/443
(Kubernetes API / HTTPS), and the cross-namespace exceptions wired in
`helmfile/apps/common/values-defaultdeny.yaml.gotmpl` (Keycloak OIDC on
80/443, Messages mail submission on 25). NetworkPolicies are additive, so app
charts with their own egress rules are unaffected; the baseline only
restricts pods no other egress policy covers.

## Troubleshooting

- If `helmfile` fails on secrets, provide `-s "$SOPS_AGE_KEY"` to `./scripts/test.sh`.
- If `conftest` is missing, install it and rerun the script.
- If docs commands fail, run `yarn` again in `docs/`.

## Kubernetes

Everything is deploy on fundement, an NDSCloud based on gardener and metalstack. You can use kubectl commands to investigate how the applications run.

## Products used

We use allow of opensource products. Also allot from LaSuite. For deetails information about the lasuite products you can investigate the git repostitory on github. it often contains a helmchart you can use as example.

LaSuite Docs: <https://github.com/suitenumerique/docs/tree/main/src/helm/impress>
LaSuite Drive: <https://github.com/suitenumerique/drive/tree/main/src/helm/drive>
LaSuite Messages: <https://github.com/suitenumerique/messages>
LaSuite Calendar: <https://github.com/suitenumerique/calendars/>
LaSuite Meet: <https://github.com/suitenumerique/meet/tree/main/src/helm/meet>
LaSuite Projects: <https://github.com/suitenumerique/projects>
LaSuite conversations: <https://github.com/suitenumerique/conversations/tree/main/src/helm/conversations>
LaSuite Dictaphone: <https://github.com/suitenumerique/dictaphone/tree/main/src/helm/dictaphone>
Bureaublad: <https://github.com/MinBZK/bureaublad>
Element Synaps and web: <https://github.com/element-hq/element-docker-demo>
Livekit: <https://github.com/livekit/livekit>
LaSuite Contacts: <https://github.com/suiteterritoriale/contacts>
LaSuite Find: <https://github.com/suitenumerique/find>
LaSuite Menshen (find dependency, token exchange): <https://github.com/suitenumerique/menshen>
LaSuite Hub: <https://github.com/suitenumerique/hub>
