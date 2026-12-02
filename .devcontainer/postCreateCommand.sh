#!/usr/bin/env bash

cd /tmp/

# install node version manager
wget -qO- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh" # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion" # This loads nvm bash_completion

# install node version
nvm install v22.17.1

# get architecture an system properties
ARCH=$(dpkg --print-architecture)
if [ "$ARCH" = amd64 ]; then
  ARCH_X86_FIX=x86_64
else
  ARCH_X86_FIX="$ARCH"
fi
SYSTEM=$(uname)

# install prettier (pinned to the version CI installs)
npm install -g prettier@3.10.1

# install pip
sudo apt update
sudo apt-get -y install python3-pip

# install pre-commit hook
pip3 install pre-commit gitlint requests

# install helm (pinned to the version CI installs)
wget -O - https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash -s -- --version v4.3.2

# install helmfile
wget -O helmfile.tar.gz https://github.com/helmfile/helmfile/releases/download/v1.8.6/helmfile_1.8.6_${SYSTEM}_${ARCH}.tar.gz
tar -xzf helmfile.tar.gz
sudo mv helmfile /usr/local/bin

# install helm plugins (pinned, matches what `helmfile init` installs in CI).
# Helm 4 requires --verify=false for unverified plugin sources.
helm plugin install --verify=false https://github.com/jkroepke/helm-secrets --version v4.7.11
helm plugin install --verify=false https://github.com/databus23/helm-diff --version v3.15.15
helm plugin install --verify=false https://github.com/aslafy-z/helm-git --version v1.5.2
helm plugin install --verify=false https://github.com/hypnoglow/helm-s3 --version v0.17.2
helm plugin install --verify=false https://github.com/losisin/helm-values-schema-json.git --version v2.6.1

# install conftest (pinned to the version CI uses)
CONFTEST_VERSION=0.71.1
wget "https://github.com/open-policy-agent/conftest/releases/download/v${CONFTEST_VERSION}/conftest_${CONFTEST_VERSION}_${SYSTEM}_${ARCH_X86_FIX}.tar.gz"
tar xzf conftest_${CONFTEST_VERSION}_${SYSTEM}_${ARCH_X86_FIX}.tar.gz
sudo mv conftest /usr/local/bin

# install open policy agent (same OPA release conftest bundles)
wget -O opa https://github.com/open-policy-agent/opa/releases/download/v1.21.1/opa_${SYSTEM}_${ARCH}_static
sudo mv opa /usr/local/bin
chmod +x /usr/local/bin/opa

# install regal (pinned)
wget -O regal https://github.com/StyraInc/regal/releases/download/v0.43.0/regal_${SYSTEM}_${ARCH_X86_FIX}
sudo mv regal /usr/local/bin
sudo chmod +x /usr/local/bin/regal

# install age
sudo apt install age

# install sops (pinned)
wget -O sops https://github.com/getsops/sops/releases/download/v3.13.3/sops-v3.13.3.${SYSTEM}.${ARCH}
sudo mv sops /usr/local/bin/sops
sudo chmod +x /usr/local/bin/sops

# kubeconform
wget -O kubeconform.tar.gz https://github.com/yannh/kubeconform/releases/download/v0.8.0/kubeconform-${SYSTEM}-${ARCH}.tar.gz
tar -xzf kubeconform.tar.gz
sudo mv kubeconform /usr/local/bin/kubeconform
sudo chmod +x /usr/local/bin/kubeconform
