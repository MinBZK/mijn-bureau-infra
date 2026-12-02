{{/*

SPDX-License-Identifier: EUPL-1.2
*/}}

{{/*
Ollama-specific resource presets.
Ollama requires significant resources for LLM inference.
Minimum ~2 CPU and 8 GiB RAM for small models (3B parameters).
Memory scales with model size: ~1 GiB per billion parameters (quantized Q4).
Presets below "2xlarge" are overridden to meet Ollama's minimum requirements.
*/}}
{{- define "ollama.resources.preset" -}}
{{- $presets := dict
  "nano" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "micro" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "small" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "medium" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "large" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "xlarge" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "4" "memory" "12Gi" "ephemeral-storage" "2Gi")
   )
  "2xlarge" (dict
      "requests" (dict "cpu" "2" "memory" "8Gi" "ephemeral-storage" "50Mi")
      "limits" (dict "cpu" "8" "memory" "16Gi" "ephemeral-storage" "2Gi")
   )
 }}
{{- if hasKey $presets .type -}}
{{- index $presets .type | toYaml -}}
{{- else -}}
{{- printf "ERROR: Preset key '%s' invalid. Allowed values are %s" .type (join "," (keys $presets)) | fail -}}
{{- end -}}
{{- end -}}

{{/*
Return Ollama resources, merging GPU limits into the configured resources or
the selected resource preset.
*/}}
{{- define "ollama.resources" -}}
{{- $resources := deepCopy (.Values.ollama.resources | default dict) -}}
{{- if not $resources -}}
  {{- if ne .Values.ollama.resourcesPreset "none" -}}
    {{- $resources = include "ollama.resources.preset" (dict "type" .Values.ollama.resourcesPreset) | fromYaml -}}
  {{- else -}}
    {{- $resources = dict -}}
  {{- end -}}
{{- end -}}
{{- if .Values.ollama.gpu.enabled -}}
  {{- $limits := deepCopy (get $resources "limits" | default dict) -}}
  {{- if or (eq .Values.ollama.gpu.type "nvidia") (not .Values.ollama.gpu.type) -}}
    {{- if and .Values.ollama.gpu.mig .Values.ollama.gpu.mig.enabled -}}
      {{- range $key, $value := .Values.ollama.gpu.mig.devices -}}
        {{- $_ := set $limits (printf "nvidia.com/mig-%s" $key) $value -}}
      {{- end -}}
    {{- else -}}
      {{- $_ := set $limits (.Values.ollama.gpu.nvidiaResource | default "nvidia.com/gpu") (.Values.ollama.gpu.number | default 1) -}}
    {{- end -}}
  {{- end -}}
  {{- if eq .Values.ollama.gpu.type "amd" -}}
    {{- $_ := set $limits "amd.com/gpu" (.Values.ollama.gpu.number | default 1) -}}
  {{- end -}}
  {{- $_ := set $resources "limits" $limits -}}
{{- end -}}
{{- toYaml $resources -}}
{{- end -}}
