---
sidebar_position: 160
---

# Ollama

_Where this fits: this page covers deployment. How to use it: [AI assistant (Conversations)](../user-guide/conversations.md)._

MijnBureau supplies an installation of [Ollama](https://ollama.com/). Ollama is a lightweight
framework for building and running LLMs locally. It opens an OpenAI compatible interface for your AI LLMs.

## Purpose

:::warning Demo Use Only
The default llama3.2:1b model is **NOT suitable for production or serious use cases**. This model has very limited reasoning capabilities and is intended **exclusively for demonstration and testing purposes**.
:::

The purpose of the locally deployed LLM and AI endpoint in this product is solely for
_demo purposes_. For this reason an extremely lightweight model is chosen: [llama3.2:1b](https://ollama.com/library/llama3.2:1b).

This model has only 1 billion parameters, making it:

- **Very limited** in reasoning and analytical capabilities
- **Unsuitable** for complex tasks, coding assistance, or production workloads
- **Intended only** to demonstrate that AI integration works

The small size of this model (1.3GB) means it fits easily into memory, but comes at the cost of significantly reduced capabilities compared to larger, more capable models.

You can use a bigger model if you have GPUs available. To get a list of all available models see the [library](https://ollama.com/library).

## Implementation notes

Ollama needs to be able to download the configured model and requires internet access on port 443
(and 80 for some registry redirects). The API is exposed on port 11434. The chart allows ingress on
that port from other namespaces so Conversations, Messages, Docs and Bureaublad can reach the
`ollama` Service.

Models are stored on a ReadWriteOnce PersistentVolumeClaim mounted at `/home/ollama/.ollama`. The
Deployment uses the `Recreate` strategy so a single pod owns the volume.

## Configuration

To configure this solution, you can override the default settings for your environment. The defaults are
located in the folder `helmfile/environments/default`.

| Name                           | Description                          |
| ------------------------------ | ------------------------------------ |
| `application.ollama.enabled`   | Enable Ollama                        |
| `application.ollama.namespace` | The Kubernetes namespace name        |
| `application.ollama.model`     | AI Model to use                      |
| `application.ollama.gpu.*`     | GPU type, count and optional MIG     |
| `container.ollama.*`           | Container settings to overwrite      |
| `ai.llm.*`                     | Application configuration for ollama |
| `resource.ollama.*`            | Resource configuration               |
| `pvc.ollama.*`                 | Storage configuration                |

### GPU

Ollama can use an NVIDIA or AMD GPU. Enable it per environment:

```yaml
application:
  ollama:
    gpu:
      enabled: true
      type: nvidia # or amd
      number: 1
```

For NVIDIA MIG slices, set `application.ollama.gpu.mig.enabled: true` and map each slice to a
count under `application.ollama.gpu.mig.devices`. The chart adds the matching GPU limits and node
tolerations.

## Performance Requirements

For smooth ~5 second responses with llama3.2:1b (1.3GB model):

### Single User

- **CPU**: 2-4 cores (modern processors, 2GHz+)
- **Memory**: 3-4GB RAM (1.3GB model + runtime overhead)
- The chart's Ollama presets request 2 CPU and 8Gi memory (limits 4 CPU and 12Gi) so the default
  preset is sufficient. Override `resource.ollama.*` for larger models or workloads.

### Multiple Users (~5 simultaneous)

- **CPU**: 6-8 cores or configure `OLLAMA_NUM_PARALLEL`
- **Memory**: 6-8GB RAM (shared model + multiple request contexts)
- Consider horizontal autoscaling (already configured in helmfile)

### Configuration Options

You can tune Ollama's performance using environment variables in your helmfile configuration:

```yaml
container:
  ollama:
    extraEnv:
      - name: OLLAMA_NUM_PARALLEL
        value: "4" # Controls parallel requests per model
      - name: OLLAMA_MAX_QUEUE
        value: "512" # Maximum queued requests
      - name: OLLAMA_MAX_LOADED_MODELS
        value: "1" # Maximum concurrent models
```

Resource limits can be adjusted via `resource.ollama.*` in your helmfile values.

## Your own AI LLM

If you do not want to deploy Ollama but want to use your own AI system disable ollama by setting `application.ollama.enabled: false` and configure your AI endpoint in `ai.llm.*`. See [AI services](./ai-services.md) for configuration examples. MijnBureau does not promote or prefer any AI provider; the choice is up to your organisation.
