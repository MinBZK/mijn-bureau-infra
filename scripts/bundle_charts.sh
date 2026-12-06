#!/usr/bin/env bash

# Download every chart version pinned in helmfile/environments/default/
# chart-versions.yaml into a directory. The release workflow tars and signs the
# result so an air-gapped install has the exact chart set a release used.
#
# Usage:
#   ./scripts/bundle_charts.sh [output-dir]
#
# Environment:
#   CHARTS_REGISTRY  Registry to pull from. Default oci://ghcr.io/minbzk/charts.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REGISTRY="${CHARTS_REGISTRY:-oci://ghcr.io/minbzk/charts}"
OUTPUT_DIR="${1:-charts}"

if ! command -v helm >/dev/null 2>&1; then
  echo "helm is required but was not found." >&2
  exit 1
fi

if ! python3 -c "import yaml" >/dev/null 2>&1; then
  echo "python3 with PyYAML is required (pip install -r scripts/requirements.txt)." >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

while read -r name version; do
  [[ -n "$name" ]] || continue
  echo "Pulling $name:$version from $REGISTRY"
  helm pull "$REGISTRY/$name" --version "$version" --destination "$OUTPUT_DIR"
done < <(
  python3 - "$ROOT" <<'PY'
import os
import sys

import yaml

root = sys.argv[1]
with open(os.path.join(root, "helmfile/environments/default/chart-versions.yaml")) as handle:
    pins = yaml.safe_load(handle)["charts"]["versions"]

for name, version in sorted(pins.items()):
    print(name, version)
PY
)

echo "Downloaded $(find "$OUTPUT_DIR" -name '*.tgz' | wc -l | tr -d ' ') chart(s) into $OUTPUT_DIR"
