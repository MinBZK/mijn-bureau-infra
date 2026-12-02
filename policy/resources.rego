package main

import rego.v1

# Concrete resource requests and limits, ported from the openDesk Kyverno
# policy "require-requests-limits".
#
# The generic presence checks that used to live in policy/containers.rego
# accepted any single key under resources.limits/requests. This rule closes
# that loophole for containers that do set resources: once a container
# configures requests or limits at all, it must set
#
#   resources.requests.cpu, resources.requests.memory, resources.limits.memory
#
# A container with no resources block at all only warns. Whether every pod
# must carry its own resources depends on the install: the demo environment
# deliberately renders with `global.resourcesPreset: "none"` and relies on
# the scheduler, not on per-pod values. Denying there would fail a documented,
# intentional configuration.
#
# Levels:
#
# - Deployment/StatefulSet/DaemonSet/Job/Pod with a partial resources block:
#   deny. No rendered workload violates this today, so the stricter rule does
#   not change the default or production baseline.
# - CronJob with a partial resources block: warn. The LaSuite
#   malware-analysis CronJobs ship resources: {}; promote to deny after those
#   charts pin resources.
# - Any workload kind without any resources: warn.

required_resource_fields := {"requests.cpu", "requests.memory", "limits.memory"}

resource_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Job", "Pod"}

resource_cronjob_kinds := {"CronJob"}

resource_all_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob", "Pod"}

resource_pod_spec(resource) := resource.spec if {
	resource.kind == "Pod"
}

resource_pod_spec(resource) := resource.spec.jobTemplate.spec.template.spec if {
	resource.kind == "CronJob"
}

resource_pod_spec(resource) := resource.spec.template.spec if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet", "Job"}
}

resource_containers(pod) := containers if {
	containers := array.concat(
		object.get(pod, "containers", []),
		object.get(pod, "initContainers", []),
	)
}

resource_configured(container) if {
	count(object.get(object.get(container, "resources", {}), "requests", {})) > 0
}

resource_configured(container) if {
	count(object.get(object.get(container, "resources", {}), "limits", {})) > 0
}

resource_field_present(container, "requests.cpu") if {
	container.resources.requests.cpu
}

resource_field_present(container, "requests.memory") if {
	container.resources.requests.memory
}

resource_field_present(container, "limits.memory") if {
	container.resources.limits.memory
}

resource_missing(container) := missing if {
	missing := {field |
		some field in required_resource_fields
		not resource_field_present(container, field)
	}
}

warn contains msg if {
	input.kind in resource_all_kinds
	pod := resource_pod_spec(input)
	some container in resource_containers(pod)
	not resource_configured(container)
	msg := sprintf("%s/%s: container '%s' has no resource requests or limits (ensure a LimitRange or resource preset applies)", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
	input.kind in resource_kinds
	pod := resource_pod_spec(input)
	some container in resource_containers(pod)
	resource_configured(container)
	missing := resource_missing(container)
	count(missing) > 0
	msg := sprintf("%s/%s: container '%s' sets resources but must also set %s", [input.kind, input.metadata.name, container.name, concat(", ", sort(missing))])
}

warn contains msg if {
	input.kind in resource_cronjob_kinds
	pod := resource_pod_spec(input)
	some container in resource_containers(pod)
	resource_configured(container)
	missing := resource_missing(container)
	count(missing) > 0
	msg := sprintf("%s/%s: container '%s' sets resources but must also set %s", [input.kind, input.metadata.name, container.name, concat(", ", sort(missing))])
}
