#!/usr/bin/env python3
"""Generate ArgoCD Applications for one MijnBureau environment.

This is the prototype generator for the "generated apps + native Helm"
deployment model. It does not render Kubernetes resources. It produces:

1. Plain values per Helm release, via `helmfile write-values`.
2. One ArgoCD Application per Helm release, pointing at the chart and the
   generated values through a multi-source Application.
3. A namespace Application, a root app-of-apps Application, an AppProject,
   a review summary and a publish script.

Generated values contain derived secrets (`derivePassword` output). They are
written under `gitops/generated/`, which is gitignored. Publish them to a
scratch branch explicitly; never commit them to `main`.

Examples:
  # every enabled app in the demo environment
  export MIJNBUREAU_MASTER_PASSWORD=...
  ./scripts/gitops/generate_app.py --environment demo

  # one app only
  ./scripts/gitops/generate_app.py --app docs --environment demo

  # review
  find gitops/generated/demo -type f
  cat gitops/generated/demo/summary.md

  # publish to a scratch branch ArgoCD can read
  gitops/generated/demo/publish.sh
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
from collections import defaultdict
from typing import NoReturn

import yaml

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# Namespaces that are not an app instance namespace.
PLATFORM_NAMESPACES = {"", "kube-system", "monitoring", "mijnbureau-gatewayapi"}
PLATFORM_GROUP = "_platform"
NAMESPACES_GROUP = "_namespaces"

# Releases that hold data-plane dependencies run before the app chart.
# Ordered from most to least foundational.
DEPENDENCY_WAVES = {
  "-externalsecret": -35,
  "-cluster-credentials": -30,
  "-cluster": -25,
  "-valkey": -20,
  "-seaweedfs": -20,
  "-opensearch": -20,
  "-minio": -20,
  "-menshen": -20,
  "-nginx": 10,
  "-config-cli": 10,
}

PLATFORM_WAVE = -200
NAMESPACES_WAVE = -300


def die(message: str) -> NoReturn:
  print(f"error: {message}", file=sys.stderr)
  raise SystemExit(1)


def run(cmd: list[str], *, capture: bool = True) -> subprocess.CompletedProcess:
  print(f"+ {' '.join(cmd)}", file=sys.stderr)
  try:
    # The ArgoCD prototype renders the charts from this checkout and publishes
    # them together with the generated Applications, so do not pull the pinned
    # OCI charts.
    env = {**os.environ, "CHARTS_SOURCE": "local"}
    return subprocess.run(
      cmd,
      cwd=REPO_ROOT,
      check=True,
      text=True,
      env=env,
      stdout=subprocess.PIPE if capture else None,
      stderr=subprocess.PIPE if capture else None,
    )
  except subprocess.CalledProcessError as exc:
    if exc.stderr:
      print(exc.stderr.strip(), file=sys.stderr)
    if exc.stdout:
      print(exc.stdout.strip(), file=sys.stderr)
    die(f"command failed with exit code {exc.returncode}: {' '.join(cmd)}")


def require_tool(name: str) -> None:
  if subprocess.run(
    ["sh", "-c", f"command -v {name}"], cwd=REPO_ROOT, capture_output=True
  ).returncode != 0:
    die(f"{name} is required but was not found on PATH")


def group_for_namespace(namespace: str) -> str:
  if namespace in PLATFORM_NAMESPACES:
    return PLATFORM_GROUP
  if namespace.startswith("mijnbureau-"):
    return namespace[len("mijnbureau-") :]
  return namespace


def list_releases(environment: str, app: str | None) -> list[dict]:
  result = run(["helmfile", "-e", environment, "list", "--output", "json"])
  try:
    releases = json.loads(result.stdout)
  except json.JSONDecodeError as exc:
    die(f"could not parse helmfile list output: {exc}")

  selected = []
  skipped = []
  for release in releases:
    if not (release.get("enabled") and release.get("installed")):
      skipped.append(release["name"])
      continue
    group = group_for_namespace(release.get("namespace") or "")
    if app and group != app:
      continue
    selected.append(release)

  if skipped:
    print(f"skipping releases (enabled=false or installed=false): {', '.join(skipped)}", file=sys.stderr)
  return selected


def write_values(environment: str, releases: list[dict], out_dir: str) -> dict[str, str]:
  """Render plain values per release and move them into the output tree.

  Returns a mapping of release name to repo-relative values path.
  """
  staging = os.path.join(out_dir, ".values-staging")
  if os.path.isdir(staging):
    shutil.rmtree(staging)
  os.makedirs(staging, exist_ok=True)

  run(
    [
      "helmfile",
      "-e",
      environment,
      "write-values",
      "--output-file-template",
      os.path.join(staging, "{{ .Release.Name }}.yaml"),
    ]
  )

  paths: dict[str, str] = {}
  for release in releases:
    name = release["name"]
    group = group_for_namespace(release.get("namespace") or "")
    src = os.path.join(staging, f"{name}.yaml")
    if not os.path.isfile(src):
      die(f"helmfile did not write values for release {name} (expected {src})")
    dst = os.path.join(out_dir, "values", group, f"{name}.yaml")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.move(src, dst)
    paths[name] = os.path.relpath(dst, REPO_ROOT)

  shutil.rmtree(staging, ignore_errors=True)
  return paths


def resolve_chart(chart: str, group: str) -> str:
  """Map a helmfile chart reference to a repo-relative chart directory."""
  if chart.startswith("../common/charts/"):
    candidate = f"helmfile/apps/common/charts/{os.path.basename(chart)}"
    if os.path.isdir(os.path.join(REPO_ROOT, candidate)):
      return candidate
    die(f"common chart not found: {candidate}")

  name = os.path.basename(chart)
  local = f"helmfile/apps/{group}/charts/{name}"
  if os.path.isdir(os.path.join(REPO_ROOT, local)):
    return local

  matches = sorted(
    os.path.relpath(p, REPO_ROOT)
    for p in glob.glob(os.path.join(REPO_ROOT, "helmfile/apps/*/charts", name))
    if os.path.isdir(p)
  )
  if len(matches) == 1:
    return matches[0]
  die(f"cannot resolve chart {chart!r} for group {group!r}; candidates: {matches}")


def sync_wave(release: str, group: str) -> int:
  if group == PLATFORM_GROUP:
    return PLATFORM_WAVE
  if release != group:
    for suffix, wave in DEPENDENCY_WAVES.items():
      if release.endswith(suffix):
        return wave
  return 0


def application_manifest(
  *,
  environment: str,
  project: str,
  repo_url: str,
  revision: str,
  release: dict,
  group: str,
  chart_path: str,
  values_path: str,
  automated: bool,
  argocd_namespace: str,
) -> dict:
  name = release["name"]
  namespace = release["namespace"]
  wave = sync_wave(name, group)

  manifest = {
    "apiVersion": "argoproj.io/v1alpha1",
    "kind": "Application",
    "metadata": {
      "name": f"mijnbureau-{environment}-{name}",
      "namespace": argocd_namespace,
      "annotations": {"argocd.argoproj.io/sync-wave": str(wave)},
      "labels": {
        "mijnbureau/app": group,
        "mijnbureau/environment": environment,
        "mijnbureau/release": name,
      },
    },
    "spec": {
      "project": project,
      "sources": [
        {
          "repoURL": repo_url,
          "targetRevision": revision,
          "path": chart_path,
          "helm": {
            "releaseName": name,
            "valueFiles": [f"$values/{values_path}"],
          },
        },
        {
          "repoURL": repo_url,
          "targetRevision": revision,
          "ref": "values",
        },
      ],
      "destination": {
        "server": "https://kubernetes.default.svc",
        "namespace": namespace,
      },
      "syncPolicy": {
        "syncOptions": [
          "CreateNamespace=true",
          "ApplyOutOfSyncOnly=true",
          "SkipDryRunOnMissingResource=true",
        ],
        "retry": {
          "limit": 5,
          "backoff": {"duration": "10s", "factor": 2, "maxDuration": "5m"},
        },
      },
    },
  }
  if automated:
    manifest["spec"]["syncPolicy"]["automated"] = {"prune": True, "selfHeal": False}
  return manifest


def namespaces_application_manifest(
  *,
  environment: str,
  project: str,
  repo_url: str,
  revision: str,
  path: str,
  automated: bool,
  argocd_namespace: str,
) -> dict:
  manifest = {
    "apiVersion": "argoproj.io/v1alpha1",
    "kind": "Application",
    "metadata": {
      "name": f"mijnbureau-{environment}-namespaces",
      "namespace": argocd_namespace,
      "annotations": {"argocd.argoproj.io/sync-wave": str(NAMESPACES_WAVE)},
      "labels": {"mijnbureau/app": NAMESPACES_GROUP, "mijnbureau/environment": environment},
    },
    "spec": {
      "project": project,
      "source": {
        "repoURL": repo_url,
        "targetRevision": revision,
        "path": path,
        "directory": {"recurse": True},
      },
      "destination": {"server": "https://kubernetes.default.svc", "namespace": argocd_namespace},
      "syncPolicy": {"syncOptions": ["CreateNamespace=true"]},
    },
  }
  if automated:
    manifest["spec"]["syncPolicy"]["automated"] = {"prune": True, "selfHeal": False}
  return manifest


def project_manifest(
  *,
  environment: str,
  repo_url: str,
  namespaces: list[str],
  argocd_namespace: str,
) -> dict:
  destinations = [{"server": "https://kubernetes.default.svc", "namespace": argocd_namespace}]
  for namespace in namespaces:
    destinations.append({"server": "https://kubernetes.default.svc", "namespace": namespace})

  return {
    "apiVersion": "argoproj.io/v1alpha1",
    "kind": "AppProject",
    "metadata": {
      "name": f"mijnbureau-{environment}",
      "namespace": argocd_namespace,
    },
    "spec": {
      "description": f"MijnBureau prototype ({environment})",
      "sourceRepos": [repo_url],
      "destinations": destinations,
      "clusterResourceWhitelist": [
        {"group": "", "kind": "Namespace"},
        {"group": "rbac.authorization.k8s.io", "kind": "ClusterRole"},
        {"group": "rbac.authorization.k8s.io", "kind": "ClusterRoleBinding"},
        {"group": "external-secrets.io", "kind": "ClusterSecretStore"},
      ],
      "namespaceResourceBlacklist": [
        {"group": "", "kind": "ResourceQuota"},
        {"group": "", "kind": "LimitRange"},
      ],
      "orphanedResources": {"warn": True},
    },
  }


def root_manifest(
  *,
  environment: str,
  project: str,
  repo_url: str,
  revision: str,
  apps_path: str,
  automated: bool,
  argocd_namespace: str,
) -> dict:
  manifest = {
    "apiVersion": "argoproj.io/v1alpha1",
    "kind": "Application",
    "metadata": {
      "name": f"mijnbureau-{environment}-root",
      "namespace": argocd_namespace,
      "labels": {"mijnbureau/environment": environment, "mijnbureau/app": "root"},
    },
    "spec": {
      "project": project,
      "source": {
        "repoURL": repo_url,
        "targetRevision": revision,
        "path": apps_path,
        "directory": {"recurse": True},
      },
      "destination": {"server": "https://kubernetes.default.svc", "namespace": argocd_namespace},
      "syncPolicy": {"syncOptions": ["CreateNamespace=true", "ApplyOutOfSyncOnly=true"]},
    },
  }
  if automated:
    manifest["spec"]["syncPolicy"]["automated"] = {"prune": True, "selfHeal": False}
  return manifest


def chart_dependency_dirs(chart_paths: list[str]) -> list[str]:
  """Return repo-relative `charts/` directories that hold vendored subcharts.

  ArgoCD does not build Helm dependencies on its own. Any Application that
  points at a chart with vendored subcharts needs those files on the Git
  revision ArgoCD reads.
  """
  dirs: list[str] = []
  for chart_path in sorted(set(chart_paths)):
    vendor_dir = os.path.join(REPO_ROOT, chart_path, "charts")
    if os.path.isdir(vendor_dir) and os.listdir(vendor_dir):
      dirs.append(os.path.join(chart_path, "charts"))
  return dirs


def write_publish_script(out_dir: str, revision: str, dep_dirs: list[str], label: str) -> str:
  path = os.path.join(out_dir, "publish.sh")
  lines = [
    "#!/usr/bin/env bash",
    "# Publish the generated prototype to a scratch branch ArgoCD can read.",
    "# Review this script before running it. It commits derived secrets.",
    "set -euo pipefail",
    "",
    f"git add -f {os.path.relpath(out_dir, REPO_ROOT)}",
  ]
  for dep in dep_dirs:
    lines.append(f"git add -f {dep}")
  lines += [
    f"git commit -m 'chore(gitops): {label} prototype'",
    f"git push origin HEAD:{revision}",
    "",
  ]
  with open(path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(lines))
  os.chmod(path, 0o755)
  return path


def write_summary(out_dir: str, rows: list[dict], environment: str) -> str:
  path = os.path.join(out_dir, "summary.md")
  lines = [
    f"# Generated ArgoCD Applications ({environment})",
    "",
    "| App | Release | Wave | Chart | Namespace |",
    "| --- | --- | --- | --- | --- |",
  ]
  for row in rows:
    lines.append(
      f"| `{row['group']}` | `{row['release']}` | {row['wave']} | `{row['chart']}` | `{row['namespace']}` |"
    )
  lines.append("")
  with open(path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(lines))
  return path


def dump_yaml(path: str, data: dict) -> None:
  os.makedirs(os.path.dirname(path), exist_ok=True)
  with open(path, "w", encoding="utf-8") as handle:
    yaml.safe_dump(data, handle, sort_keys=False, default_flow_style=False)


def main() -> int:
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("--app", default=None, help="Only this app (default: every enabled app)")
  parser.add_argument("--environment", default="demo", help="Helmfile environment (default: demo)")
  parser.add_argument("--repo-url", default=None, help="Git repo ArgoCD reads (default: git origin)")
  parser.add_argument("--revision", default=None, help="Git revision with generated files (default: gitops-<environment>)")
  parser.add_argument("--argocd-namespace", default="argocd")
  parser.add_argument("--automated", action="store_true", help="Enable automated sync (off for review)")
  parser.add_argument("--skip-deps", action="store_true", help="Do not run helmfile deps before generating")
  args = parser.parse_args()

  if not os.environ.get("MIJNBUREAU_MASTER_PASSWORD"):
    die("MIJNBUREAU_MASTER_PASSWORD must be set")

  require_tool("helmfile")
  require_tool("git")

  environment = args.environment
  revision = args.revision or f"gitops-{environment}"
  repo_url = args.repo_url or run(["git", "remote", "get-url", "origin"]).stdout.strip()
  if not repo_url:
    die("could not determine repo URL; pass --repo-url")

  releases = list_releases(environment, args.app)
  if not releases:
    die(f"no enabled releases found for environment {environment}" + (f" and app {args.app}" if args.app else ""))

  if not args.skip_deps:
    print("building chart dependencies (helmfile deps)", file=sys.stderr)
    run(["helmfile", "-e", environment, "deps"])

  label = args.app or environment
  out_dir = os.path.join(REPO_ROOT, "gitops", "generated", label)
  apps_dir = os.path.join(out_dir, "apps")

  # Generated output is disposable. Remove stale files so a previous run with
  # different values, apps or release names cannot leak into this one.
  if os.path.isdir(out_dir):
    shutil.rmtree(out_dir)
  os.makedirs(out_dir, exist_ok=True)

  print(f"rendering values for {len(releases)} release(s)", file=sys.stderr)
  values_paths = write_values(environment, releases, out_dir)

  project = f"mijnbureau-{environment}"
  rows: list[dict] = []
  chart_paths: list[str] = []
  namespaces: set[str] = set()

  for release in releases:
    name = release["name"]
    namespace = release.get("namespace") or ""
    group = group_for_namespace(namespace)
    chart_path = resolve_chart(release["chart"], group)
    chart_paths.append(chart_path)
    if namespace:
      namespaces.add(namespace)

    manifest = application_manifest(
      environment=environment,
      project=project,
      repo_url=repo_url,
      revision=revision,
      release=release,
      group=group,
      chart_path=chart_path,
      values_path=values_paths[name],
      automated=args.automated,
      argocd_namespace=args.argocd_namespace,
    )
    dump_yaml(os.path.join(apps_dir, group, f"{name}.yaml"), manifest)
    rows.append(
      {
        "group": group,
        "release": name,
        "wave": sync_wave(name, group),
        "chart": chart_path,
        "namespace": namespace,
      }
    )

  # Namespaces are created explicitly so the platform group can target them
  # before any app Application runs.
  namespace_dir = os.path.join(out_dir, "namespaces")
  app_namespaces = sorted(ns for ns in namespaces if ns.startswith("mijnbureau-"))
  for namespace in app_namespaces:
    dump_yaml(
      os.path.join(namespace_dir, f"{namespace}.yaml"),
      {"apiVersion": "v1", "kind": "Namespace", "metadata": {"name": namespace}},
    )

  if app_namespaces:
    dump_yaml(
      os.path.join(apps_dir, f"{NAMESPACES_GROUP}.yaml"),
      namespaces_application_manifest(
        environment=environment,
        project=project,
        repo_url=repo_url,
        revision=revision,
        path=os.path.relpath(namespace_dir, REPO_ROOT),
        automated=args.automated,
        argocd_namespace=args.argocd_namespace,
      ),
    )

  dump_yaml(
    os.path.join(out_dir, "project.yaml"),
    project_manifest(
      environment=environment,
      repo_url=repo_url,
      namespaces=sorted(namespaces | {"kube-system"}),
      argocd_namespace=args.argocd_namespace,
    ),
  )
  dump_yaml(
    os.path.join(out_dir, "root.yaml"),
    root_manifest(
      environment=environment,
      project=project,
      repo_url=repo_url,
      revision=revision,
      apps_path=os.path.relpath(apps_dir, REPO_ROOT),
      automated=args.automated,
      argocd_namespace=args.argocd_namespace,
    ),
  )

  dep_dirs = chart_dependency_dirs(chart_paths)
  publish_script = write_publish_script(out_dir, revision, dep_dirs, label)
  summary = write_summary(out_dir, sorted(rows, key=lambda r: (r["group"], r["wave"], r["release"])), environment)

  groups = sorted({row["group"] for row in rows})
  print()
  print(f"wrote {out_dir}")
  print(f"  apps:       {len(rows)} Application(s) across {len(groups)} group(s)")
  print(f"  groups:     {', '.join(groups)}")
  print(f"  namespaces: {len(app_namespaces)}")
  print(f"  summary:    {os.path.relpath(summary, REPO_ROOT)}")
  print()
  print("Next steps:")
  print("  1. Review summary.md and the generated Applications.")
  print("  2. Review and run the publish script (it force-adds generated values")
  print("     and the vendored chart dependencies):")
  print(f"       {os.path.relpath(publish_script, REPO_ROOT)}")
  print("  3. Apply the bootstrap objects once:")
  print(f"       kubectl apply -f {os.path.relpath(os.path.join(out_dir, 'project.yaml'), REPO_ROOT)}")
  print(f"       kubectl apply -f {os.path.relpath(os.path.join(out_dir, 'root.yaml'), REPO_ROOT)}")
  print()
  print("Note: set application.instanceLabelKey=argocd.argoproj.io/instance in")
  print("argocd-cm before the first sync, or the charts' app.kubernetes.io/instance")
  print("selectors will be overwritten by ArgoCD.")
  return 0


if __name__ == "__main__":
  raise SystemExit(main())
