package main

import rego.v1

# Liveness and readiness probes, ported from the openDesk Kyverno policy
# "require-health-and-liveness-check".
#
# Scope: long-running workloads only. Jobs and CronJobs are one-shot and
# cannot be probed meaningfully, which is also why openDesk excludes them.
# Containers that legitimately have no probes - config-merging sidecars,
# database wait helpers, workers - opt out with the pod template annotation
# policies.mijnbureau.nl/skip-probe-check: "true".
#
# The openDesk policy also requires livenessProbe.periodSeconds > 0. This rule
# does not: Kubernetes defaults that field to 10 seconds, so a missing value
# is not a hardening gap.
#
# Level: warn. Six rendered containers miss a probe today.

probe_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Pod"}

probe_opt_out_annotation := "policies.mijnbureau.nl/skip-probe-check"

probe_pod_spec(resource) := resource.spec if {
	resource.kind == "Pod"
}

probe_pod_spec(resource) := resource.spec.template.spec if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet"}
}

probe_template_metadata(resource) := resource.metadata if {
	resource.kind == "Pod"
}

probe_template_metadata(resource) := resource.spec.template.metadata if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet"}
}

probe_opted_out(resource) if {
	probe_template_metadata(resource).annotations[probe_opt_out_annotation] == "true"
}

warn contains msg if {
	input.kind in probe_kinds
	not probe_opted_out(input)
	pod := probe_pod_spec(input)
	some container in object.get(pod, "containers", [])
	not container.livenessProbe
	msg := sprintf("%s/%s: container '%s' has no livenessProbe", [input.kind, input.metadata.name, container.name])
}

warn contains msg if {
	input.kind in probe_kinds
	not probe_opted_out(input)
	pod := probe_pod_spec(input)
	some container in object.get(pod, "containers", [])
	not container.readinessProbe
	msg := sprintf("%s/%s: container '%s' has no readinessProbe", [input.kind, input.metadata.name, container.name])
}
