{{/*

SPDX-License-Identifier: EUPL-1.2
*/}}

{{/*
Return the proper Ollama image name
*/}}
{{- define "ollama.image" -}}
{{- $imageRoot := deepCopy .Values.ollama.image -}}
{{- if and .Values.ollama.gpu.enabled (eq .Values.ollama.gpu.type "amd") (not $imageRoot.tag) -}}
{{- $_ := set $imageRoot "tag" (printf "%s-rocm" .Chart.AppVersion) -}}
{{- end -}}
{{ include "common.images.image" (dict "imageRoot" $imageRoot "global" .Values.global "chart" .Chart) }}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "ollama.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.ollama.image) "context" $) -}}
{{- end -}}

{{/*
Create the name of the service account to use
*/}}
{{- define "ollama.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
    {{ default (include "common.names.fullname" .) .Values.serviceAccount.name }}
{{- else -}}
    {{ default "default" .Values.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return the models mount path used when creating models from inline templates
*/}}
{{- define "ollama.modelsMountPath" -}}
{{- printf "%s/models" (.Values.persistence.mountPath | default "/root/.ollama") -}}
{{- end -}}

{{/*
Compile all warnings into a single message.
*/}}
{{- define "ollama.validateValues" -}}
{{- $messages := list -}}
{{- $messages := without $messages "" -}}
{{- $message := join "\n" $messages -}}

{{- if $message -}}
{{-   printf "\nVALUES VALIDATION:\n%s" $message -}}
{{- end -}}
{{- end -}}
