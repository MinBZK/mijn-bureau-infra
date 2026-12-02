package main

import rego.v1

# Image registry guardrails, adapted from the openDesk Kyverno policies
# "template-image-registries" and "template-imagepullsecrets". Those
# templates assert placeholder values in openDesk's own CI; the rules here
# operate on real manifests:
#
# - every image must name its registry explicitly. Without a registry the
#   container runtime silently falls back to Docker Hub.
#   Level: deny. All rendered images are fully qualified today.
# - the registry must be a known public registry, otherwise the policy warns.
#   Operators running an internal mirror or cache add their registry to
#   allowed_registries below; that is the only place to change.
#
# The openDesk imagePullSecrets template is not ported: whether a registry
# requires authentication is not visible in a rendered manifest, so it cannot
# be decided from output alone.

registry_kinds := {"Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob", "Pod"}

# Public upstream registries used by MijnBureau and its dependencies. Extend
# this set for an internal registry mirror.
allowed_registries := {
	"docker.io",
	"index.docker.io",
	"registry-1.docker.io",
	"quay.io",
	"ghcr.io",
	"gcr.io",
	"registry.k8s.io",
	"oci.element.io",
	"codeberg.org",
	"registry.gitlab.com",
}

registry_pod_spec(resource) := resource.spec if {
	resource.kind == "Pod"
}

registry_pod_spec(resource) := resource.spec.jobTemplate.spec.template.spec if {
	resource.kind == "CronJob"
}

registry_pod_spec(resource) := resource.spec.template.spec if {
	resource.kind in {"Deployment", "StatefulSet", "DaemonSet", "Job"}
}

registry_containers(pod) := containers if {
	containers := array.concat(
		object.get(pod, "containers", []),
		object.get(pod, "initContainers", []),
	)
}

# An explicit registry is the first path segment when it looks like a host:
# a domain (contains a dot), a host with a port, or localhost.
image_registry_explicit(image) if {
	first := split(image, "/")[0]
	count(split(image, "/")) > 1
	contains(first, ".")
}

image_registry_explicit(image) if {
	first := split(image, "/")[0]
	count(split(image, "/")) > 1
	contains(first, ":")
}

image_registry_explicit(image) if {
	first := split(image, "/")[0]
	count(split(image, "/")) > 1
	first == "localhost"
}

image_registry(image) := split(image, "/")[0] if {
	image_registry_explicit(image)
}

image_registry(image) := "docker.io" if {
	not contains(image, "/")
}

deny contains msg if {
	input.kind in registry_kinds
	pod := registry_pod_spec(input)
	some container in registry_containers(pod)
	not image_registry_explicit(container.image)
	msg := sprintf("%s/%s: image '%s' must include an explicit registry (for example docker.io/library/nginx:1.27)", [input.kind, input.metadata.name, container.image])
}

warn contains msg if {
	input.kind in registry_kinds
	pod := registry_pod_spec(input)
	some container in registry_containers(pod)
	registry := image_registry(container.image)
	not allowed_registries[registry]
	msg := sprintf("%s/%s: container '%s' pulls from registry '%s', which is not in the policy allowlist", [input.kind, input.metadata.name, container.name, registry])
}
