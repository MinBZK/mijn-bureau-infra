#!/usr/bin/env bash

# Validate chart version hygiene for a pull request.
#
# Checks:
#   1. Every changed chart has a new Chart.yaml version.
#   2. Every chart's version matches the pin in
#      helmfile/environments/default/chart-versions.yaml.
#   3. Every chart with a changed values.yaml also updates values.schema.json.
#
# Usage:
#   ./scripts/check_chart_versions.sh                 # diff against origin/main
#   ./scripts/check_chart_versions.sh --base origin/main
#
# Requires python3 with PyYAML (see scripts/requirements.txt).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --base)
      BASE="$2"
      shift 2
      ;;
    -h | --help)
      sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$BASE" ]]; then
  if git -C "$ROOT" rev-parse --verify --quiet origin/main >/dev/null; then
    BASE="origin/main"
  elif git -C "$ROOT" rev-parse --verify --quiet HEAD^ >/dev/null; then
    BASE="HEAD^"
  else
    echo "No base commit found. Pass --base <git-ref>." >&2
    exit 1
  fi
fi

if ! git -C "$ROOT" rev-parse --verify --quiet "$BASE" >/dev/null; then
  echo "Base ref '$BASE' does not exist." >&2
  exit 1
fi

if ! python3 -c "import yaml" >/dev/null 2>&1; then
  echo "python3 with PyYAML is required (pip install -r scripts/requirements.txt)." >&2
  exit 1
fi

chart_field() {
  local field="$1"
  python3 -c 'import sys, yaml; print(yaml.safe_load(sys.stdin).get(sys.argv[1], "") or "")' "$field"
}

chart_version() {
  local ref="$1"
  local chart_file="$2"
  git -C "$ROOT" show "$ref:$chart_file" 2>/dev/null | chart_field version
}

changed_charts="$(
  git -C "$ROOT" diff --name-only --diff-filter=ACMR "$BASE"...HEAD -- helmfile/apps |
    grep -E '^helmfile/apps/[^/]+/charts/[^/]+/' |
    sed -E 's#^(helmfile/apps/[^/]+/charts/[^/]+)/.*#\1#' |
    sort -u || true
)"

failures=0

if [[ -n "$changed_charts" ]]; then
  while IFS= read -r dir; do
    [[ -f "$ROOT/$dir/Chart.yaml" ]] || continue

    name="$(chart_field name <"$ROOT/$dir/Chart.yaml")"
    type="$(chart_field type <"$ROOT/$dir/Chart.yaml")"
    current="$(chart_field version <"$ROOT/$dir/Chart.yaml")"
    previous="$(chart_version "$BASE" "$dir/Chart.yaml")"

    # Documentation and packaging-ignore files do not change the rendered
    # manifests, so they do not force a version bump on an existing chart.
    render_changes="$(
      git -C "$ROOT" diff --name-only --diff-filter=ACMR "$BASE"...HEAD -- "$dir" |
        grep -v -E '/(README\.md|PATCHES\.md|\.helmignore)$' || true
    )"

    if [[ -n "$previous" && "$previous" == "$current" && -n "$render_changes" ]]; then
      echo "FAIL: $dir ($name) changed but Chart.yaml version stayed at $current." >&2
      echo "      Bump the chart version, update chart-versions.yaml, and publish." >&2
      failures=$((failures + 1))
    fi

    if [[ "$type" != "library" && -f "$ROOT/$dir/values.yaml" && -f "$ROOT/$dir/values.schema.json" ]]; then
      if git -C "$ROOT" diff --name-only --diff-filter=ACMR "$BASE"...HEAD -- "$dir/values.yaml" | grep -q . &&
        ! git -C "$ROOT" diff --name-only --diff-filter=ACMR "$BASE"...HEAD -- "$dir/values.schema.json" | grep -q .; then
        echo "FAIL: $dir/values.yaml changed but values.schema.json did not." >&2
        echo "      Run ./scripts/generate_schemas.sh." >&2
        failures=$((failures + 1))
      fi
    fi
  done <<<"$changed_charts"
fi

pin_output="$(
  python3 - "$ROOT" <<'PY'
import glob
import os
import sys

import yaml

root = sys.argv[1]
pin_file = os.path.join(root, "helmfile/environments/default/chart-versions.yaml")

with open(pin_file) as handle:
    pins = yaml.safe_load(handle)["charts"]["versions"]

charts = {}
for chart_file in glob.glob(os.path.join(root, "helmfile/apps/*/charts/*/Chart.yaml")):
    with open(chart_file) as handle:
        chart = yaml.safe_load(handle)
    if chart.get("type") == "library":
        continue
    charts[chart["name"]] = (str(chart["version"]), os.path.dirname(chart_file))

failures = 0
for name, (version, path) in sorted(charts.items()):
    if name not in pins:
        print(f"FAIL: {name} is not pinned in chart-versions.yaml ({path}).", file=sys.stderr)
        failures += 1
    elif str(pins[name]) != version:
        print(
            f"FAIL: {name} Chart.yaml is {version} but chart-versions.yaml pins {pins[name]}.",
            file=sys.stderr,
        )
        failures += 1

for name in sorted(set(pins) - set(charts)):
    print(f"FAIL: chart-versions.yaml pins {name}, but no chart with that name exists.", file=sys.stderr)
    failures += 1

sys.exit(1 if failures else 0)
PY
)" || failures=$((failures + 1))
if [[ -n "$pin_output" ]]; then
  echo "$pin_output" >&2
fi

if [[ "$failures" -gt 0 ]]; then
  echo
  echo "$failures chart version check(s) failed." >&2
  exit 1
fi

echo "Chart version checks passed."
