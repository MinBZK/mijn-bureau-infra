# ArgoCD deployment model (prototype)

This directory holds the generated ArgoCD objects for the "generated apps +
native Helm" model. It is a review prototype, not yet wired into CI.

## Model

`helmfile` is no longer used to apply. It is used once to resolve the templated
environment into plain values:

1. `helmfile write-values` renders the `.gotmpl` values, including
   `derivePassword`, into plain YAML per Helm release.
2. `scripts/gitops/generate_app.py` emits one ArgoCD `Application` per Helm
   release. Each Application points at the chart and at the generated values
   through a multi-source Application.
3. A root app-of-apps `Application` and an `AppProject` bootstrap the set.
4. ArgoCD renders the Helm charts itself, so Helm hooks (`pre-install`,
   `post-install`) keep working.

No Kubernetes manifests are pre-rendered.

## Generate

Every enabled app in an environment:

```bash
export MIJNBUREAU_MASTER_PASSWORD=...
./scripts/gitops/generate_app.py --environment demo
```

One app only:

```bash
./scripts/gitops/generate_app.py --app docs --environment demo
```

Output is written to `gitops/generated/`, which is gitignored because the
values contain derived secrets.

```
gitops/generated/<env>/
  project.yaml          # AppProject
  root.yaml             # app-of-apps root
  publish.sh            # force-adds generated values + chart deps
  summary.md            # app/release/wave table
  namespaces/           # Namespace manifests, synced first
  apps/
    _namespaces.yaml    # Application -> namespaces/
    _platform/          # gateway, defaultdeny
    <app>/<release>.yaml
  values/
    <app>/<release>.yaml
```

## Sync waves

| Wave | What                                          |
| ---- | --------------------------------------------- |
| -300 | `namespaces` Application                      |
| -200 | `_platform` (gateway, defaultdeny)            |
| -30  | `<app>-cluster-credentials`                   |
| -25  | `<app>-cluster`                               |
| -20  | valkey, seaweedfs, opensearch, minio, menshen |
| 0    | app chart and its components                  |
| 10   | `<app>-nginx`, `keycloak-config-cli`          |

ArgoCD applies Application waves in order and waits for each child Application
to be healthy before the next wave. That preserves the database-before-app
ordering that Helmfile provided through `needs`.

## Secrets

The generated values contain `derivePassword` output. They are gitignored and
must only be published to a scratch branch that ArgoCD can read, never to
`main`. The target state is `secrets.backend: external`, so values carry only
non-secret config and External Secrets supplies the rest.

## Publish and bootstrap

```bash
gitops/generated/demo/publish.sh   # review before running
kubectl apply -f gitops/generated/demo/project.yaml
kubectl apply -f gitops/generated/demo/root.yaml
```

Before the first sync, set the tracking label so the charts' selectors are not
overwritten:

```bash
kubectl -n argocd patch cm argocd-cm --type merge -p \
  '{"data":{"application.instanceLabelKey":"argocd.argoproj.io/instance"}}'
kubectl -n argocd rollout restart deploy/argocd-application-controller
```

## Known caveats

- **Chart dependencies.** ArgoCD does not build Helm dependencies. `publish.sh`
  force-adds the vendored `charts/` directories. A fresh checkout without them
  will fail to render.
- **Same-repo multi-source.** The Applications use the same `repoURL` twice (a
  chart source and a `ref: values` source). Confirm this works on the pinned
  ArgoCD version.
- **No automated sync by default.** Pass `--automated` to enable it per
  Application. Review first.
- **Template safety.** Nothing here is install-specific. Generated values come
  from whichever environment you pass and stay out of Git.

See `examples/docs/README.md` for the single-app walkthrough and the hook
findings to record during the first real sync.
