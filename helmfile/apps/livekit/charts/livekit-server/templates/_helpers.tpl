{{/*

SPDX-License-Identifier: APACHE-2.0
*/}}

{{/*
Return the proper livekit image name
*/}}
{{- define "livekit_server.image" -}}
{{ include "common.images.image" (dict "imageRoot" .Values.livekit.image "global" .Values.global) }}
{{- end -}}

{{/*
Return the proper cronjob image name
*/}}
{{- define "cronjob.image" -}}
{{ include "common.images.image" (dict "imageRoot" .Values.cronjob.image "global" (dict)) }}
{{- end -}}

{{/*
Return the proper cronjob shell image name
*/}}
{{- define "cronjob.shellImage" -}}
{{ include "common.images.image" (dict "imageRoot" .Values.cronjob.shellImage "global" (dict)) }}
{{- end -}}

{{/*
Return the proper image name (for the init container volume-permissions image)
*/}}
{{- define "livekit_server.volumePermissions.image" -}}
{{- include "common.images.image" ( dict "imageRoot" "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "livekit_server.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.livekit.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "cronjob.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.cronjob.image .Values.cronjob.shellImage) "context" $) -}}
{{- end -}}

{{/*
Return the name of the Secret that stores the livekit credentials
*/}}
{{- define "livekit_server.secretName" -}}
{{- include "common.names.fullname" . -}}
{{- end -}}

{{/*
Create the name of the service account to use
*/}}
{{- define "livekit_server.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
    {{ default (include "common.names.fullname" .) .Values.serviceAccount.name }}
{{- else -}}
    {{ default "default" .Values.serviceAccount.name }}
{{- end -}}
{{- end -}}

{{/*
Return true if cert-manager required annotations for TLS signed certificates are set in the Ingress annotations
Ref: https://cert-manager.io/docs/usage/ingress/#supported-annotations
*/}}
{{- define "livekit_server.ingress.certManagerRequest" -}}
{{ if or (hasKey . "cert-manager.io/cluster-issuer") (hasKey . "cert-manager.io/issuer") }}
    {{- true -}}
{{- end -}}
{{- end -}}

{{/*
Compile all warnings into a single message.
*/}}

{{/*
Return the LiveKit SFU shards as a YAML list of dicts.

A LiveKit room and all of its media stay on the node that created it, so two
server pods cannot share one LoadBalancer: every shard advertises its own
external IP through NODE_IP. Each shard is therefore a single-replica
Deployment with its own LoadBalancer Service, and uses the Recreate strategy so
a rollout never runs two pods that publish the same NODE_IP.

Shard 1 keeps the unsuffixed object names (livekit-server /
livekit-livekit-server) so enabling sharding on an existing installation does
not delete and recreate the running SFU.
*/}}
{{- define "livekit_server.shards" -}}
{{- $root := . -}}
{{- $count := int ($root.Values.livekit.shards.count | default 1) -}}
{{- $ips := $root.Values.livekit.shards.loadBalancerIPs | default (list) -}}
{{- $sharded := gt $count 1 -}}
{{- if and $sharded (lt (len $ips) $count) -}}
{{- fail (printf "livekit.shards.count is %d but only %d livekit.shards.loadBalancerIPs are set; every shard needs its own external IP" $count (len $ips)) -}}
{{- end -}}
{{- $fullname := include "common.names.fullname" $root -}}
{{- $shards := list -}}
{{- range $i := until $count -}}
{{- $index := add1 $i -}}
{{- $suffix := "" -}}
{{- if gt $index 1 -}}
{{- $suffix = printf "-%d" $index -}}
{{- end -}}
{{- $ip := "" -}}
{{- if $sharded -}}
{{- $ip = index $ips $i | default "" | toString -}}
{{- if not $ip -}}
{{- fail (printf "livekit.shards.loadBalancerIPs[%d] is empty; every shard needs its own external IP" $i) -}}
{{- end -}}
{{- else -}}
{{- $ip = $root.Values.livekit.loadBalancerIP | default "" | toString -}}
{{- end -}}
{{- $shards = append $shards (dict
      "index" $index
      "name" (printf "%s%s" $fullname $suffix)
      "serviceName" (printf "livekit-%s%s" $fullname $suffix)
      "nodeIP" $ip
      "replicas" (ternary 1 (int $root.Values.livekit.replicaCount) $sharded)
      "sharded" $sharded
    ) -}}
{{- end -}}
{{- toYaml $shards -}}
{{- end -}}
