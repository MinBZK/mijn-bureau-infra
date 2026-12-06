#!/usr/bin/env bash

# Publish chart packages from this repository to an OCI registry.
#
# The chart sources stay in helmfile/apps/<app>/charts/<chart>. This script
# packages the charts that changed and pushes them as OCI artifacts, for
# example oci://ghcr.io/minbzk/charts/docs:0.1.0.
#
# Usage:
#   ./scripts/publish_charts.sh --changed-since <git-ref>
#   ./scripts/publish_charts.sh --all
#   ./scripts/publish_charts.sh --chart helmfile/apps/docs/charts/docs
#
# Environment:
#   CHARTS_REGISTRY    Registry to push to. Default oci://ghcr.io/minbzk/charts.
#   COSIGN_PRIVATE_KEY Sign charts with this key. Without it, cosign signs
#                      keyless (requires an OIDC token, e.g. in GitHub Actions).
#
# The run is idempotent: a chart version that already exists is skipped unless
# --force is passed. Versions are immutable by convention, so changing a
# published chart requires a version bump.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REGISTRY="${CHARTS_REGISTRY:-oci://ghcr.io/minbzk/charts}"
CHANGED_SINCE=""
SINGLE_CHART=""
PUBLISH_ALL=false
DRY_RUN=false
FORCE=false
SKIP_SIGN=false

usage() {
  sed -n '2,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --registry)
      REGISTRY="$2"
      shift 2
      ;;
    --changed-since)
      CHANGED_SINCE="$2"
      shift 2
      ;;
    --chart)
      SINGLE_CHART="$2"
      shift 2
      ;;
    --all)
      PUBLISH_ALL=true
      shift
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --force)
      FORCE=true
      shift
      ;;
    --skip-sign)
      SKIP_SIGN=true
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if ! command -v helm >/dev/null 2>&1; then
  echo "helm is required but was not found." >&2
  exit 1
fi

REGISTRY="${REGISTRY%/}"
if [[ "$REGISTRY" != oci://* ]]; then
  echo "CHARTS_REGISTRY must start with oci:// (got: $REGISTRY)" >&2
  exit 1
fi
IMAGE_REGISTRY="${REGISTRY#oci://}"

chart_dirs() {
  if [[ -n "$SINGLE_CHART" ]]; then
    if [[ "$SINGLE_CHART" = /* ]]; then
      echo "$SINGLE_CHART"
    else
      (cd "$ROOT/$SINGLE_CHART" && pwd)
    fi
    return
  fi

  if [[ -n "$CHANGED_SINCE" ]]; then
    (cd "$ROOT" && git diff --name-only --diff-filter=ACMR "$CHANGED_SINCE"...HEAD -- helmfile/apps) |
      grep -E '^helmfile/apps/[^/]+/charts/[^/]+/' |
      sed -E 's#^(helmfile/apps/[^/]+/charts/[^/]+)/.*#\1#' |
      sort -u
    return
  fi

  if [[ "$PUBLISH_ALL" == true ]]; then
    find "$ROOT/helmfile/apps" -name Chart.yaml -type f |
      sed -E 's#/Chart.yaml$##' |
      sort -u
    return
  fi

  echo "Choose one of --all, --changed-since, or --chart." >&2
  exit 1
}

# Read a top-level Chart.yaml field. `helm show chart` ignores the dependency
# entries, which also contain `name:` and `version:` keys.
chart_field() {
  local dir="$1"
  local field="$2"
  helm show chart "$dir" | awk -v field="$field" '$0 ~ "^" field ":" { gsub(/"/, "", $2); print $2; exit }'
}

PACKAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$PACKAGE_DIR"' EXIT

published=()
skipped=()
failed=()

while IFS= read -r dir; do
  [[ -n "$dir" ]] || continue
  [[ -f "$dir/Chart.yaml" ]] || continue

  name="$(chart_field "$dir" name)"
  version="$(chart_field "$dir" version)"
  type="$(chart_field "$dir" type)"

  if [[ -z "$name" || -z "$version" ]]; then
    echo "Skipping $dir: Chart.yaml has no name or version." >&2
    failed+=("$dir")
    continue
  fi

  if [[ "$type" == "library" ]]; then
    echo "Skipping library chart $name ($dir)."
    continue
  fi

  chart_ref="$REGISTRY/$name"
  image_ref="$IMAGE_REGISTRY/$name:$version"

  if [[ "$DRY_RUN" != true ]] && helm show chart "$chart_ref" --version "$version" >/dev/null 2>&1; then
    if [[ "$FORCE" != true ]]; then
      echo "Skipping $name:$version: already published at $chart_ref."
      skipped+=("$name:$version")
      continue
    fi
    echo "Overwriting $name:$version because --force was passed."
  fi

  # `helm lint` needs the environment values (several charts read values such
  # as .Values.secrets.external). Chart linting is done by `helmfile lint` in
  # CI; here we only need a valid package.
  echo "Packaging $name:$version from $dir"
  if grep -q '^dependencies:' "$dir/Chart.yaml" && ! helm dependency build "$dir" >/dev/null; then
    echo "helm dependency build failed for $dir" >&2
    failed+=("$name:$version")
    continue
  fi

  if ! helm package "$dir" --destination "$PACKAGE_DIR" >/dev/null; then
    echo "helm package failed for $dir" >&2
    failed+=("$name:$version")
    continue
  fi

  package="$PACKAGE_DIR/$name-$version.tgz"
  if [[ ! -f "$package" ]]; then
    echo "Expected package $package was not created." >&2
    failed+=("$name:$version")
    continue
  fi

  if [[ "$DRY_RUN" == true ]]; then
    echo "[dry-run] packaged $name:$version from $dir; would push to $chart_ref"
    continue
  fi

  push_output="$(helm push "$package" "$REGISTRY")"
  echo "$push_output"

  if [[ "$SKIP_SIGN" != true ]]; then
    if command -v cosign >/dev/null 2>&1; then
      digest="$(printf '%s\n' "$push_output" | awk 'tolower($1) == "digest:" { print $2; exit }')"
      sign_ref="$image_ref"
      if [[ -n "$digest" ]]; then
        sign_ref="$IMAGE_REGISTRY/$name@$digest"
      fi
      if [[ -n "${COSIGN_PRIVATE_KEY:-}" ]]; then
        cosign sign --yes --key env://COSIGN_PRIVATE_KEY "$sign_ref"
      else
        cosign sign --yes "$sign_ref"
      fi
    else
      echo "cosign not found; $name:$version was pushed without a signature." >&2
    fi
  fi

  published+=("$name:$version")
done < <(chart_dirs)

echo
if [[ ${#published[@]} -gt 0 ]]; then
  echo "Published ${#published[@]} chart(s):"
  printf '  %s\n' "${published[@]}"
fi
if [[ ${#skipped[@]} -gt 0 ]]; then
  echo "Skipped ${#skipped[@]} already published chart(s):"
  printf '  %s\n' "${skipped[@]}"
fi
if [[ ${#failed[@]} -gt 0 ]]; then
  echo "Failed ${#failed[@]} chart(s):" >&2
  printf '  %s\n' "${failed[@]}" >&2
  exit 1
fi
