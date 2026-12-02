package main
import rego.v1

# Cluster-scoped kinds legitimately have no metadata.namespace. Without this
# allowlist the rule misfires for downstream operators that add cluster-wide
# resources (cert-manager ClusterIssuer, Kyverno ClusterPolicy, CRDs, ...).
cluster_scoped_kinds := {
	"APIService",
	"CertificateSigningRequest",
	"ClusterIssuer",
	"ClusterPolicy",
	"ClusterRole",
	"ClusterRoleBinding",
	"ClusterSecretStore",
	"CustomResourceDefinition",
	"FlowSchema",
	"GatewayClass",
	"IngressClass",
	"MutatingWebhookConfiguration",
	"Namespace",
	"PersistentVolume",
	"PriorityClass",
	"PriorityLevelConfiguration",
	"RuntimeClass",
	"StorageClass",
	"ValidatingAdmissionPolicy",
	"ValidatingAdmissionPolicyBinding",
	"ValidatingWebhookConfiguration",
	"VolumeAttachment",
}

# for all namespaced kubernetes manifests require namespace in metadata
deny contains msg if {
  not input.metadata.namespace
  not cluster_scoped_kinds[input.kind]
  msg := sprintf("Resource %q of kind %q does not have a namespace defined.", [input.metadata.name, input.kind])
}
