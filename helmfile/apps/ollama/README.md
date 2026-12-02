# Ollama

This directory contains the helmfile for [Ollama](https://github.com/ollama/ollama), a lightweight
framework for building and running LLMs locally. The chart in `charts/ollama` follows the
MijnBureau chart template (ADR-MB-008 and ADR-MB-011).

## Purpose

**⚠️ DEMO USE ONLY: The default llama3.2:1b model is NOT suitable for production or serious use cases. ⚠️**

The purpose of the locally deployed LLM and AI endpoint in this product is solely for
_demo purposes_. For this reason an extremely lightweight model is chosen: llama3.2:1b.

This model has only 1 billion parameters, making it very limited in reasoning capabilities and
unsuitable for complex tasks, coding assistance, or production workloads. The small size of this
model (1.3GB) means it fits easily into memory, but comes at the cost of significantly reduced
capabilities.

## Implementation notes

Ollama needs to be able to download the configured model and for this egress must be allowed on
port 443 (and 80 for some registry redirects); the network policy for this is wired in
`values.yaml.gotmpl`.

To allow the Ollama API to be reachable from other namespaces, ingress on port 11434 is allowed
from any source. The same port is exposed by the `ollama` ClusterIP Service, which is how
Conversations, Messages, Docs and Bureaublad reach the model.

The model store is a ReadWriteOnce PersistentVolumeClaim mounted at `/home/ollama/.ollama`.
`updateStrategy` is `Recreate` so a single pod always owns the volume.

## Configuration

Operator facing values are documented in `docs/docs/components/ollama.md` and live in
`helmfile/environments/default`:

- `application.ollama.*`: enablement, model and GPU settings
- `container.ollama.*`: image registry, repository and tag
- `resource.ollama.*`: explicit CPU and memory requests
- `pvc.ollama.*`: model volume size and storage class
- `global.resourcesPresetPerApp.ollama`: resource preset when `resource.ollama` is empty
