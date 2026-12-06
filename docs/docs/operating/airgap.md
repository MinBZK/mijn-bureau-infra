---
sidebar_position: 100
---

# Airgap

Airgapped environments, which lack internet access, require special preparation. This documentation outlines the steps needed to set up MijnBureau in such environments. Ensure all required tools, repositories, charts, and containers are downloaded and transferred to a datastore that can be moved to the airgapped environment.

---

## Download Tools

Download the following tools and their required plugins:

- **Helmfile**: [Installation Guide](https://helmfile.readthedocs.io/en/latest/#installation)
- **Helm**: [Installation Guide](https://helm.sh/docs/intro/install/)
- **Helm Secrets**: [Documentation](https://github.com/jkroepke/helm-secrets)
- **Helm Diff**: [Documentation](https://github.com/databus23/helm-diff)
- **Helm Git**: [Documentation](https://github.com/aslafy-z/helm-git)
- **Helm S3**: [Documentation](https://github.com/hypnoglow/helm-s3)

> Note: Additional tools may be required for testing and development, but these are typically not used in airgapped environments.

---

## Clone the Repository

Ensure you clone the MijnBureau infrastructure repository:

```bash
git clone https://github.com/MinBZK/mijn-bureau-infra
```

---

## Download Charts and Containers

Use the provided script to download all charts and containers required by MijnBureau:

```bash
./scripts/airgap_prepare.py
```

The script renders the environment with the pinned OCI charts, then downloads every chart
version in `helmfile/environments/default/chart-versions.yaml` into `output/charts`. If you
already have the repository checkout and do not want to pull charts, pass
`--charts-source local`; the charts are then taken from `helmfile/apps`.

### Charts

Every release also publishes a signed `charts-<tag>.tar.gz` that contains the exact chart
versions that release was tested with. Download it from the release page and verify it with
the same `cosign verify-blob` command as the other release artifacts.

Mirror the packaged charts into an internal OCI registry:

```bash
helm registry login registry.example.com --username <user> --password-stdin
for package in output/charts/*.tgz; do
  helm push "$package" oci://registry.example.com/charts
done
```

Then point the installation at the mirror by setting `CHARTS_REGISTRY` (or overriding
`charts.registry` in your environment values):

```bash
CHARTS_REGISTRY=oci://registry.example.com/charts helmfile -e <environment> apply
```

If the environment has no chart registry at all, install from the repository checkout with
`CHARTS_SOURCE=local`, which renders the charts in `helmfile/apps` directly.

## Create Custom Containers

Some containers require internet access to download plugins, apps, or models during runtime. In particular:

- **Ollama**: Needs internet access to download AI models.
- **Nextcloud**: Needs internet access to download apps, such as the essential OpenID Connect app.

In airgapped environments, these downloads will fail. To avoid issues, we recommend pre-building custom container images that already include all required models (for Ollama) and apps (for Nextcloud). Download and bundle these dependencies in advance, then transfer the custom images to your airgapped environment.

If you encounter issues, review the container logs to identify missing dependencies and update your custom images accordingly.

We have airgapped prebuild containers on our backlog, but did not yet have time for this.
