package main

import rego.v1

# Pod Security Standards ("restricted") guardrails that are not already
# enforced elsewhere in this package:
#
# - privileged, allowPrivilegeEscalation, runAsNonRoot, runAsUser=0, hostPath
#   and hostNetwork/hostPID/hostIPC live in policy/containers.rego
# - readOnlyRootFilesystem and an explicit runAsGroup live in
#   policy/hardening.rego
#
# Ported from the openDesk Kyverno policy "pod-security-restricted", which
# delegates validation to the upstream Pod Security Admission library. Rego
# cannot call that library, so the parts that apply to this repository are
# spelled out here.
#
# Levels:
#
# - seccompProfile and capabilities.drop: warn. Rendered manifests currently
#   miss an explicit seccomp profile on 26 workloads and capabilities.drop on
#   one sidecar. Promote to deny once the charts ship hardened defaults.
# - hostPort: deny. No rendered workload uses host ports.

pod_security_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob", "Pod"}

pod_security_allowed_seccomp_types := {"RuntimeDefault", "Localhost"}

pod_security_pod_spec(resource) := resource.spec if {
	resource.kind == "Pod"
}

pod_security_pod_spec(resource) := resource.spec.jobTemplate.spec.template.spec if {
	resource.kind == "CronJob"
}

pod_security_pod_spec(resource) := resource.spec.template.spec if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet", "Job"}
}

pod_security_containers(pod) := containers if {
	containers := array.concat(
		object.get(pod, "containers", []),
		object.get(pod, "initContainers", []),
	)
}

pod_security_seccomp_set(security_context) if {
	security_context.seccompProfile.type in pod_security_allowed_seccomp_types
}

pod_security_container_seccomp_set(pod, container) if {
	pod_security_seccomp_set(object.get(pod, "securityContext", {}))
}

pod_security_container_seccomp_set(pod, container) if {
	pod_security_seccomp_set(object.get(container, "securityContext", {}))
}

pod_security_drops_all_capabilities(container) if {
	drop := object.get(
		object.get(object.get(container, "securityContext", {}), "capabilities", {}),
		"drop",
		[],
	)
	some capability in drop
	capability == "ALL"
}

warn contains msg if {
	input.kind in pod_security_kinds
	pod := pod_security_pod_spec(input)
	some container in pod_security_containers(pod)
	not pod_security_container_seccomp_set(pod, container)
	msg := sprintf("%s/%s: container '%s' has no seccomp profile (set securityContext.seccompProfile.type to RuntimeDefault or Localhost)", [input.kind, input.metadata.name, container.name])
}

warn contains msg if {
	input.kind in pod_security_kinds
	pod := pod_security_pod_spec(input)
	some container in pod_security_containers(pod)
	not pod_security_drops_all_capabilities(container)
	msg := sprintf("%s/%s: container '%s' must drop all capabilities (securityContext.capabilities.drop must contain ALL)", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
	input.kind in pod_security_kinds
	pod := pod_security_pod_spec(input)
	some container in pod_security_containers(pod)
	some port in object.get(container, "ports", [])
	port.hostPort
	msg := sprintf("%s/%s: container '%s' exposes hostPort %v, which is not allowed", [input.kind, input.metadata.name, container.name, port.hostPort])
}
