package main

import rego.v1

# Hardening beyond the Pod Security Standards, ported from the openDesk
# Kyverno policy "require-hardened-securitycontext":
#
# - every container runs with a read-only root filesystem
# - every container has a non-root group, set on the container itself or
#   inherited from the pod
#
# Level: warn. Only the element-web "inject-bureaublad-button" sidecar
# violates either rule today; promote to deny once that chart is patched.

hardening_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob", "Pod"}

hardening_pod_spec(resource) := resource.spec if {
	resource.kind == "Pod"
}

hardening_pod_spec(resource) := resource.spec.jobTemplate.spec.template.spec if {
	resource.kind == "CronJob"
}

hardening_pod_spec(resource) := resource.spec.template.spec if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet", "Job"}
}

hardening_containers(pod) := containers if {
	containers := array.concat(
		object.get(pod, "containers", []),
		object.get(pod, "initContainers", []),
	)
}

hardening_nonroot_group(pod, container) if {
	group := object.get(object.get(container, "securityContext", {}), "runAsGroup", null)
	is_number(group)
	group > 0
}

hardening_nonroot_group(pod, container) if {
	group := object.get(object.get(pod, "securityContext", {}), "runAsGroup", null)
	is_number(group)
	group > 0
}

warn contains msg if {
	input.kind in hardening_kinds
	pod := hardening_pod_spec(input)
	some container in hardening_containers(pod)
	not container.securityContext.readOnlyRootFilesystem == true
	msg := sprintf("%s/%s: container '%s' must set securityContext.readOnlyRootFilesystem to true", [input.kind, input.metadata.name, container.name])
}

warn contains msg if {
	input.kind in hardening_kinds
	pod := hardening_pod_spec(input)
	some container in hardening_containers(pod)
	not hardening_nonroot_group(pod, container)
	msg := sprintf("%s/%s: container '%s' must run with a non-root group (securityContext.runAsGroup > 0 on the container or the pod)", [input.kind, input.metadata.name, container.name])
}
