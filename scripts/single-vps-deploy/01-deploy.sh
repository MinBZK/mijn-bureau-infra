#!/usr/bin/env bash
# Usage: ./01-deploy.sh <domain> <email> <master-password>
# Runs steps 1-4 of the MijnBureau Hetzner quickstart.
# Must be run as root on a fresh Ubuntu 24.04 server.
#
# The domain is persisted to /etc/mijnbureau/domain so the later scripts in
# this folder pick it up automatically — you only pass it here.
set -euo pipefail

DOMAIN="${1:?Usage: $0 <domain> <email> <master-password>}"
EMAIL="${2:?Usage: $0 <domain> <email> <master-password>}"
MASTER_PASSWORD="${3:?Usage: $0 <domain> <email> <master-password>}"

# Persist the domain for the later scripts (02-networking.sh, 03-...).
mkdir -p /etc/mijnbureau
echo "${DOMAIN}" > /etc/mijnbureau/domain

# Helm 4 requires helmfile >= 1.2.0; keep this in sync with CI.
HELMFILE_V=1.8.6

echo "==> [1/5] Installing k3s, Helm, Helmfile"
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644" sh -
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash
curl -fsSL "https://github.com/helmfile/helmfile/releases/download/v${HELMFILE_V}/helmfile_${HELMFILE_V}_linux_amd64.tar.gz" \
  | tar -xz -C /usr/local/bin helmfile
helm plugin install --verify=false https://github.com/databus23/helm-diff

echo "==> [2/5] Installing cert-manager and ClusterIssuer"
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.16.2/cert-manager.yaml
kubectl -n cert-manager rollout status deploy/cert-manager-webhook --timeout=180s

kubectl apply -f - <<YAML
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata: { name: letsencrypt-prod }
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: ${EMAIL}
    privateKeySecretRef: { name: letsencrypt-prod-account-key }
    solvers: [{ http01: { ingress: { class: traefik } } }]
YAML

echo "==> [3/5] Cloning repo and writing config"
cd /root
git clone https://github.com/MinBZK/mijn-bureau-infra
cd mijn-bureau-infra

cat > helmfile/environments/demo/mijnbureau.yaml.gotmpl <<YAML
---
global:
  domain: "${DOMAIN}"
  resourcesPreset: "none"
  resourcesPresetPerApp:
    collabora: "none"
    elementweb: "none"
    keycloak: "none"
    ollama: "none"
    synapse: "none"
    livekit: "none"
    meet: { backend: "none", frontend: "none" }
    nextcloud: "none"
    docs: { backend: "none", frontend: "none", celery: "none", yProvider: "none", docspec: "none" }
    drive: { backend: "none", frontend: "none" }
    conversations: { backend: "none", frontend: "none" }
    messages: { backend: "none", worker: "none", frontend: "none", mta: "none", opensearch: "none" }
    bureaublad: { backend: "none", frontend: "none" }
  tls:
    enabled: true
    selfSigned: false

cluster:
  routingMode: ingress
  ingress:
    type: traefik
    annotations:
      cert-manager.io/cluster-issuer: letsencrypt-prod
  networking:
    podSubnet:
      - "10.42.0.0/16"
    serviceSubnet:
      - "10.43.0.0/16"

application:
  ollama:
    enabled: false
  # Antivirus is disabled for this install. To re-enable, set enabled: true.
  clamav:
    enabled: false
  keycloak:    { namespace: mb-keycloak }
  element:     { namespace: mb-element }
  collabora:   { namespace: mb-collabora }
  nextcloud:   { namespace: mb-nextcloud }
  livekit:     { namespace: mb-livekit }
  meet:        { namespace: mb-meet }
  docs:        { namespace: mb-docs }
  messages:    { namespace: mb-messages }
  bureaublad:  { namespace: mb-bureaublad }

authentication:
  oidc:
    issuer: "https://id.${DOMAIN}/realms/mijnbureau"
    discovery_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/.well-known/openid-configuration"
    authorization_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/auth"
    token_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/token"
    introspection_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/token/introspect"
    userinfo_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/userinfo"
    end_session_endpoint: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/logout"
    jwks_uri: "https://id.${DOMAIN}/realms/mijnbureau/protocol/openid-connect/certs"

YAML

echo "==> [4/5] Installing the CloudNativePG operator"
kubectl apply --server-side -f \
  https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.27/releases/cnpg-1.27.4.yaml
kubectl rollout status deployment \
  -n cnpg-system cnpg-controller-manager --timeout=180s

echo "==> [5/5] Deploying (this takes 10-20 minutes)"
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
export MIJNBUREAU_MASTER_PASSWORD="${MASTER_PASSWORD}"
export MIJNBUREAU_CREATE_NAMESPACES=true

yes | helmfile init || true
helmfile -e demo apply --skip-diff-on-install

echo ""
echo "Deploy complete. Continue with steps 5-6 of the guide (networking workarounds + post-deploy fixes)."
echo "Domain: ${DOMAIN}"
