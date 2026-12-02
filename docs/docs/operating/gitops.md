---
sidebar_position: 110
---

# GitOps

To implement GitOps in your infrastructure, you can use tools such as [Flux](https://fluxcd.io/) or [ArgoCD](https://argo-cd.readthedocs.io/en/stable/). This documentation focuses on configuring ArgoCD, as Flux does not natively support Helmfile at this time.

:::warning The master password is an input, not an output

Argo CD renders the manifests, so the repo server needs
`MIJNBUREAU_MASTER_PASSWORD` **before** it can generate anything. Every database,
Keycloak, LiveKit and application secret is derived from that one value (see
[Derived secrets](./secrets/derived.md)). Nothing in the Helmfile charts creates
it; you provide it to Argo CD as a Kubernetes `Secret`, and it must never end up
in Git or in an `Application` manifest.

:::

## ArgoCD

ArgoCD supports Helm, Kustomize, and Jsonnet out of the box. Since this project uses Helmfile, you need to add Helmfile support to ArgoCD using a ConfigManagementPlugin. For more details, refer to the [official ArgoCD documentation](https://argo-cd.readthedocs.io/en/stable/operator-manual/config-management-plugins/).

### Step 1: Add the Helmfile plugin to ArgoCD

Create a `ConfigManagementPlugin` in a ConfigMap within the namespace where ArgoCD is deployed:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: helmfile-plugin-config
  namespace: argocd
data:
  plugin.yaml: |
    apiVersion: argoproj.io/v1alpha1
    kind: ConfigManagementPlugin
    metadata:
      name: helmfile
    spec:
      version: v1.1
      init:
        command: [sh, -c]
        args:
          - helmfile init
      generate:
        command: [sh, -c]
        args:
          - |
            set -eu

            # Non-secret: which environment to render.
            env_name="${ARGOCD_ENV_ENVIRONMENT:-demo}"

            # Secret: injected into this sidecar from the Kubernetes Secret
            # described in "Working with the master password". Sidecar
            # environment variables are not prefixed with ARGOCD_ENV_.
            : "${MIJNBUREAU_MASTER_PASSWORD:?master password not set on the CMP sidecar}"

            # Optional, only when the environment uses SOPS-encrypted values.
            # : "${SOPS_AGE_KEY:?SOPS_AGE_KEY not set on the CMP sidecar}"

            helmfile -e "$env_name" template
      discover:
        fileName: "./helmfile.yaml.gotmpl"
```

The `generate` command must write only manifests to stdout. `helmfile` writes its
progress to stderr, which Argo CD shows in the UI. Do not `echo` the password or
add `set -x`: render errors are visible to everyone who can read the Application.

### Step 2: Enable the plugin and provide the Helmfile binary

Next, configure the ArgoCD repo server to use the Helmfile plugin and ensure the Helmfile binary is available. This example uses the ArgoCD Operator, but you can apply the same approach to a standard ArgoCD installation.

```yaml
apiVersion: argoproj.io/v1beta1
kind: ArgoCD
metadata:
  name: argo
  namespace: argocd
spec:
  ...
  repo:
    volumes:
      - name: helmfile-tools
        emptyDir: {}
      - configMap:
          name: helmfile-plugin-config
        name: helmfile-plugin-config
    initContainers:
      - name: download-helmfile
        image: ghcr.io/helmfile/helmfile:v1.1.7
        command: [sh, -c]
        args:
          - cp /usr/local/bin/helmfile /helmfile-tools/helmfile && cp /usr/local/bin/helm /helmfile-tools/helm && cp -r /helm/.local/share/helm/plugins/ /helmfile-tools/plugins/
        volumeMounts:
          - mountPath: /helmfile-tools
            name: helmfile-tools
    sidecarContainers:
      - name: cmp
        command: [/var/run/argocd/argocd-cmp-server]
        image: ghcr.io/helmfile/helmfile:v1.1.7
        envFrom:
          - secretRef:
              name: mijnbureau-master-key
        volumeMounts:
          - mountPath: /var/run/argocd
            name: var-files
          - mountPath: /home/argocd/cmp-server/plugins
            name: plugins
          - mountPath: /home/argocd/cmp-server/config/plugin.yaml
            subPath: plugin.yaml
            name: helmfile-plugin-config
    volumeMounts:
      - mountPath: /usr/local/bin/helmfile
        name: helmfile-tools
        subPath: helmfile
      - mountPath: /usr/local/sbin/helm
        name: helmfile-tools
        subPath: helm
      - mountPath: /.local/share/helm/plugins/
        name: helmfile-tools
        subPath: plugins
  ...
```

With a plain (non-operator) Argo CD installation, add the same `envFrom` block to
the `cmp` sidecar of the `argocd-repo-server` Deployment.

`envFrom` copies every key of the referenced Secret into the sidecar, so it
survives Application changes and there is nothing secret in the `Application`
object. The Secret must be in the namespace where the repo server runs. When
Argo CD runs in a management cluster, create it there, not in the workload
cluster.

### Step 3: Deploy your application

With ArgoCD configured, you can now deploy your application using the following manifest:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: mijn-bureau-demo
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/MinBZK/mijn-bureau-deploy-demo.git
    path: .
    targetRevision: HEAD
    plugin:
      env:
        - name: ENVIRONMENT
          value: demo
  destination:
    server: https://kubernetes.default.svc
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

Only non-secret parameters belong under `plugin.env`. Argo CD prefixes those
variables with `ARGOCD_ENV_`, but the value is stored verbatim in the
`Application` object, so anyone with read access to the Application (and anyone
who puts it in Git) can see it. Never add `MIJNBUREAU_MASTER_PASSWORD` or
`SOPS_AGE_KEY` here.

This completes the ArgoCD configuration for deploying Helmfile-based applications.

## Alternative: generated Applications with native Helm

The plugin above renders every release with Helmfile inside Argo CD. If you
prefer to let Argo CD render each chart itself, `scripts/gitops/generate_app.py`
resolves the templated environment once into plain values and emits the Argo CD
objects for you. Pick one model per environment; do not mix both.

The generator does not render Kubernetes resources. It runs `helmfile list`,
`helmfile deps` and `helmfile write-values`, then writes everything under
`gitops/generated/<env>/`:

```text
project.yaml          AppProject for the environment
root.yaml             app-of-apps root Application
publish.sh            git add -f, commit and push to the scratch branch
summary.md            app/release/wave table
apps/                 one Application per enabled Helm release
values/               plain per-release values (contain derived secrets)
namespaces/           Namespace manifests, synced first
```

### Generate

Run from the repository root with the master password available locally:

```bash
export MIJNBUREAU_MASTER_PASSWORD=...
./scripts/gitops/generate_app.py --environment demo
```

Limit the output to one app, or skip rebuilding chart dependencies:

```bash
./scripts/gitops/generate_app.py --app docs --environment demo
./scripts/gitops/generate_app.py --environment demo --skip-deps
```

The script needs Python 3, `helmfile`, `git` and PyYAML
(`pip install -r scripts/requirements.txt`). Useful flags:

| Flag                 | Default             | Purpose                                            |
| -------------------- | ------------------- | -------------------------------------------------- |
| `--environment`      | `demo`              | Helmfile environment to resolve                    |
| `--app`              | every enabled app   | Only releases in this app group                    |
| `--repo-url`         | `git remote origin` | Repository URL Argo CD reads                       |
| `--revision`         | `gitops-<env>`      | Branch that holds the generated files              |
| `--argocd-namespace` | `argocd`            | Namespace where the Applications are created       |
| `--automated`        | off                 | Enable automated prune + self-heal per Application |
| `--skip-deps`        | off                 | Do not run `helmfile deps` before generating       |

### Review and publish

The generated values contain `derivePassword` output, so `gitops/generated/` is
gitignored. Review `summary.md`, then review and run the publish script:

```bash
gitops/generated/demo/publish.sh
```

It force-adds the generated values and the vendored chart directories, commits,
and pushes to the revision above. Never publish that branch as `main` or merge
it back: the values hold derived secrets.

### Bootstrap

Apply the AppProject and root Application once:

```bash
kubectl apply -f gitops/generated/demo/project.yaml
kubectl apply -f gitops/generated/demo/root.yaml
```

The root Application syncs `apps/` recursively, so each release gets its own
child Application. Sync waves keep the ordering Helmfile's `needs` provided:
`namespaces` (-300) and `_platform` (-200) first, then database/queue
dependencies (-35 to -20), then the app chart (0), then nginx and config jobs
(10). By default the generated Applications sync manually; add `--automated` to
enable `prune` and `selfHeal`.

Before the first sync, set the tracking label so Argo CD does not overwrite the
charts' `app.kubernetes.io/instance` selectors:

```bash
kubectl -n argocd patch cm argocd-cm --type merge -p \
  '{"data":{"application.instanceLabelKey":"argocd.argoproj.io/instance"}}'
kubectl -n argocd rollout restart deploy/argocd-application-controller
```

### Caveats

- **Chart dependencies.** Argo CD does not build Helm dependencies. `publish.sh`
  force-adds the vendored `charts/` directories; a revision without them fails
  to render.
- **Same-repo multi-source.** Each Application uses the same `repoURL` for the
  chart source and the `ref: values` source. Confirm this works on your pinned
  Argo CD version.
- **Re-generate on change.** Editing `.gotmpl` values in Git does not affect
  generated Applications until the generator and `publish.sh` run again, because
  Argo CD reads plain values from the scratch branch.
- **Ignore this plugin.** The generated model does not use the Helmfile
  ConfigManagementPlugin or the `mijnbureau-master-key` sidecar secret; the
  master password is only needed while generating.

See `gitops/README.md` for the full model and the complete sync-wave table.

## Working with the master password

`MIJNBUREAU_MASTER_PASSWORD` is the single entropy source for every generated
password. Treat it as a long-lived deployment credential, not as configuration.

### Create the Secret once

Store the master password in your password manager first, then create a Secret
in the Argo CD namespace:

```bash
printf 'MIJNBUREAU_MASTER_PASSWORD: ' >&2
read -rs MIJNBUREAU_MASTER_PASSWORD; echo
printf '%s' "$MIJNBUREAU_MASTER_PASSWORD" |
  kubectl -n argocd create secret generic mijnbureau-master-key \
    --from-file=MIJNBUREAU_MASTER_PASSWORD=/dev/stdin
unset MIJNBUREAU_MASTER_PASSWORD
```

Reading through `/dev/stdin` keeps the value out of shell history and out of the
process arguments. Add `SOPS_AGE_KEY` as a second key of the same Secret when
the environment uses SOPS-encrypted values:

```bash
kubectl -n argocd create secret generic mijnbureau-master-key \
  --from-file=MIJNBUREAU_MASTER_PASSWORD=/path/to/master \
  --from-file=SOPS_AGE_KEY=/path/to/age.key
```

For a managed setup, let the
[External Secrets Operator](./secrets/external-secrets-operator.md) (or Sealed
Secrets) own that Secret so it is not created by hand. The Secret lives next to
the Argo CD repo server, which may be a different cluster than the deployment
target:

```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: mijnbureau-master-key
  namespace: argocd
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: openbao
    kind: ClusterSecretStore
  target:
    name: mijnbureau-master-key
    creationPolicy: Owner
  data:
    - secretKey: MIJNBUREAU_MASTER_PASSWORD
      remoteRef:
        # Relative to the ClusterSecretStore mount/pathPrefix, e.g.
        # kv/data/mijnbureau/demo/master -> demo/master.
        key: demo/master
        property: password
```

### Keep it stable

The master password is not rotatable as part of a normal upgrade. Every derived
password (PostgreSQL users, Keycloak admin, Nextcloud admin, LiveKit keys, Django
`SECRET_KEY`s) changes when it changes, which locks users out of existing data
and breaks the connection strings stored in the cluster.

- Set it once per deployment and reuse it for every sync.
- Keep a backup in a password manager or vault. Losing it means losing the
  ability to reproduce the derived credentials; the running cluster still works
  until the next sync, but a fresh render generates different passwords.
- Never reuse the demo, staging and production values. They are separate
  deployments with separate data.
- Do not "fix" a login problem by changing the key. It rotates everything at
  once. See [Administration](./administration.md) for recovering individual
  credentials and [Derived secrets](./secrets/derived.md) for the derivation.

Access to the Secret is equivalent to access to every credential. Restrict
`get`/`list` on it to the repo-server service account and cluster
administrators, do not sync it into application namespaces or workload clusters,
and treat shell access to the repo server as root access.

If the key is compromised, treat it as a data migration: plan a maintenance
window, rotate the datastore and application credentials, and restore access
with the new values. Do not change the environment variable on a running
deployment and expect the existing PVCs to keep working.

### One Argo CD, different keys per environment

A sidecar has one environment, so a single `envFrom` secret means every
Application renders with the same master password. Production, staging and demo
must not share one. Either run a separate Argo CD (or at least a separate repo
server) per environment, or mount a Secret with one key per environment and let
the generate command pick the right one. Add the volume under `spec.repo.volumes`
and the mount to the existing `cmp` sidecar:

```yaml
# spec.repo in the ArgoCD CR, next to the existing volumes.
volumes:
  - name: master-keys
    secret:
      secretName: mijnbureau-master-keys
```

Add this mount to the existing `cmp` sidecar's `volumeMounts`:

```yaml
- name: master-keys
  mountPath: /etc/mijnbureau/master-keys
  readOnly: true
```

```sh
env_name="${ARGOCD_ENV_ENVIRONMENT:-demo}"
export MIJNBUREAU_MASTER_PASSWORD="$(cat "/etc/mijnbureau/master-keys/$env_name")"
```

Replace the `: "${MIJNBUREAU_MASTER_PASSWORD:?...}"` line in the plugin with this
export; `cat` fails loudly when the file for that environment does not exist.
Mounted Secret keys are files, so the value is not exposed in the Application
spec or in `printenv`.

### After changing the Secret

Environment variables are injected when the pod starts. A changed Secret does
not reach a running sidecar, so restart the repo server and hard-refresh the
Application:

```bash
kubectl -n argocd rollout restart deployment/argocd-repo-server
kubectl -n argocd get secret mijnbureau-master-key
kubectl -n argocd exec deployment/argocd-repo-server -c cmp -- \
  sh -c 'test -n "$MIJNBUREAU_MASTER_PASSWORD" && echo "master password present"'
```

The last command only checks that the variable is set; it never prints the
value.

## Troubleshooting

| Symptom                                                      | Cause                                                                                                                         |
| ------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------- |
| `requiredEnv "MIJNBUREAU_MASTER_PASSWORD"` during generation | Secret missing, wrong namespace or name, or the sidecar was not restarted after creating it                                   |
| Application stays `Unknown` after updating the Secret        | The sidecar still has the old environment; restart the repo server and hard-refresh                                           |
| Generation hangs or is killed                                | `helmfile template` for all releases can exceed the default 90 s `ARGOCD_EXEC_TIMEOUT`; raise it and the repo server timeouts |
| Sync fails because a namespace does not exist                | The plugin only renders; create the application namespaces before the first sync, or render `Namespace` objects               |
| Generated output is empty and `prune` deletes resources      | The generate command failed or wrote logs to stdout; check the render error and keep logs on stderr                           |

Argo CD caches generated manifests and errors in Redis. When you are debugging a
plugin or Secret change, use **Hard Refresh** instead of a normal refresh.
