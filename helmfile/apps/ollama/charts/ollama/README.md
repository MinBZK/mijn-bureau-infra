# Ollama

Ollama is a lightweight framework for building and running large language models locally.

This chart follows the MijnBureau Bitnami-style chart template (ADR-MB-008 and ADR-MB-011).
The GPU and model-management behavior is derived from the
[OTWLD ollama-helm](https://github.com/otwld/ollama-helm) chart (MIT).

## TL;DR

```console
helm install ollama ./helmfile/apps/ollama/charts/ollama \
  --namespace mijnbureau-ollama --create-namespace
```

## Configuration

The chart is normally deployed through `helmfile/apps/ollama/values.yaml.gotmpl`. Operator
facing values live in `helmfile/environments/default`:

| Name                         | Description                         |
| ---------------------------- | ----------------------------------- |
| `application.ollama.enabled` | Enable Ollama                       |
| `application.ollama.model`   | Model to pull and run at startup    |
| `application.ollama.gpu.*`   | GPU type, count and optional MIG    |
| `container.ollama.*`         | Image registry, repository and tag  |
| `resource.ollama.*`          | Explicit CPU and memory requests    |
| `pvc.ollama.*`               | Model volume size and storage class |
| `ai.llm.*`                   | Client configuration for other apps |

The main chart parameters are:

| Name                         | Description                                           | Default                |
| ---------------------------- | ----------------------------------------------------- | ---------------------- |
| `ollama.image.registry`      | Ollama image registry                                 | `docker.io`            |
| `ollama.image.repository`    | Ollama image repository                               | `ollama/ollama`        |
| `ollama.image.tag`           | Ollama image tag (defaults to `Chart.appVersion`)     | `""`                   |
| `ollama.containerPorts.http` | Ollama HTTP container port                            | `11434`                |
| `ollama.resourcesPreset`     | Resource preset                                       | `nano`                 |
| `ollama.resources`           | Explicit resource requests and limits                 | `{}`                   |
| `ollama.gpu.enabled`         | Request a GPU                                         | `false`                |
| `ollama.gpu.type`            | GPU type (`nvidia` or `amd`)                          | `nvidia`               |
| `ollama.gpu.number`          | Number of GPUs                                        | `1`                    |
| `ollama.gpu.nvidiaResource`  | NVIDIA resource name (for example a MIG slice)        | `nvidia.com/gpu`       |
| `ollama.gpu.mig.enabled`     | Request multiple NVIDIA MIG devices                   | `false`                |
| `ollama.gpu.mig.devices`     | MIG devices and counts                                | `{}`                   |
| `ollama.models.pull`         | Models to pull at container start                     | `[]`                   |
| `ollama.models.run`          | Models to load at container start                     | `[]`                   |
| `ollama.models.create`       | Models to create from an inline template or ConfigMap | `[]`                   |
| `ollama.insecure`            | Pass `--insecure` when pulling models                 | `false`                |
| `persistence.enabled`        | Use a PersistentVolumeClaim for the model store       | `true`                 |
| `persistence.mountPath`      | Model store mount path                                | `/home/ollama/.ollama` |
| `service.ports.http`         | Service HTTP port                                     | `11434`                |
| `networkPolicy.enabled`      | Create a NetworkPolicy                                | `true`                 |
| `ingress.enabled`            | Expose Ollama through an Ingress/HTTPRoute            | `false`                |

### GPU

Enable a GPU with:

```yaml
ollama:
  gpu:
    enabled: true
    type: nvidia
    number: 1
```

For NVIDIA MIG slices, set `ollama.gpu.mig.enabled` and map each slice to a count under
`ollama.gpu.mig.devices`. The chart adds the corresponding GPU limits and node tolerations.

### Models

The chart pulls, creates and runs models through a `postStart` hook:

```yaml
ollama:
  models:
    pull:
      - llama3.2:1b
    run:
      - llama3.2:1b
```

Set `ollama.lifecycleHooks` to replace the generated hook entirely.
