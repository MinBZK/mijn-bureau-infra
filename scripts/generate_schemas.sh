#!/usr/bin/env bash

# Generates a values.schema.json for every chart in helmfile/apps, based on the
# chart's values.yaml.
#
# Usage: ./scripts/generate_schemas.sh
#
# Requires the helm-values-schema-json plugin:
#   helm plugin install --verify=false https://github.com/losisin/helm-values-schema-json.git

set -euo pipefail

# check helm installed
if ! command -v helm &> /dev/null; then
  echo "Error: helm is not installed. Please install helm to run this script."
  exit 1
fi

# check if helm plugin is installed
if ! helm plugin list | grep -q "^schema"; then
  echo "Error: helm schema plugin is not installed. Please install it to run this script."
  echo "helm plugin install --verify=false https://github.com/losisin/helm-values-schema-json.git"
  exit 1
fi

if [[ ! -d "helmfile/apps" ]]; then
  echo "Error: helmfile/apps directory not found"
  exit 1
fi

while IFS= read -r chart; do
  dir=$(dirname "$chart")
  if [[ ! -f "$dir/values.yaml" ]]; then
    echo "No values.yaml found in $dir, skipping schema generation."
    continue
  fi

  echo "Generating schema for $dir"
  helm schema --indent 2 -f "$dir/values.yaml" -o "$dir/values.schema.json"
done < <(find helmfile/apps -name "Chart.yaml" -type f | sort)

# Drop the inferred types. A chart's values.yaml defaults are frequently a
# different kind than the values an environment sets (null vs string, an empty
# list vs a map, a float tag vs a string tag), and Helm validates the merged
# environment values against this schema. Keeping the inferred types makes
# renders fail on valid configurations. The property tree is kept for editor
# completion and documentation, but it does not constrain value kinds.
python3 - <<'PY'
import json
import pathlib


def relax(node):
    if isinstance(node, dict):
        node.pop("type", None)
        for value in node.values():
            relax(value)
    elif isinstance(node, list):
        for value in node:
            relax(value)


for schema_path in sorted(pathlib.Path("helmfile/apps").rglob("values.schema.json")):
    schema = json.loads(schema_path.read_text())
    relax(schema)
    schema_path.write_text(json.dumps(schema, indent=2) + "\n")
    print(f"Relaxed {schema_path}")
PY
