#!/usr/bin/env python3
"""Keep the JSON schemas kubeconform needs in the repo, so CI validates manifests
without downloading anything (hermetic, and no more red builds because a schema
host had a bad minute).

  vendor-schemas.py --check    offline: fail if a kind used in the repo has no schema
  vendor-schemas.py --update   fetch schemas for every kind in use, drop unused ones

Layout: tests/schemas/<group>/<kind>_<version>.json (core kinds under v1/),
which kubeconform reads with
  -schema-location 'tests/schemas/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

Sources, all pinned:
  * built-in kinds: yannh/kubernetes-json-schema, KUBERNETES_VERSION (= the clusters)
  * CRDs: datreeio/CRDs-catalog at DATREE_REF
  * Chaos Mesh (not in the catalog): generated from its CRDs at CHAOS_MESH_VERSION
    with kubeconform's openapi2jsonschema.py
Bump a pin, run --update, review the diff, commit.
"""
import argparse
import json
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

import yaml

KUBERNETES_VERSION = "v1.35.0"
YANNH_REF = "d1c4696e4196b30341bd6831f1eaead0585ce936"
DATREE_REF = "949aa8790a8382b195262b7b0655f7c91989fb62"
CHAOS_MESH_VERSION = "v2.8.10"
KUBECONFORM_VERSION = "v0.8.0"

REPO = pathlib.Path(__file__).resolve().parents[2]
OUT = REPO / "tests" / "schemas"
# Every manifest kubeconform validates (Helm values files are not manifests)
SOURCES = [REPO / "gitops", REPO / "scripts" / "game-day"]
BUILTIN_GROUPS = {
    "", "apps", "batch", "autoscaling", "policy", "networking.k8s.io", "rbac.authorization.k8s.io",
    "storage.k8s.io", "admissionregistration.k8s.io", "apiextensions.k8s.io", "scheduling.k8s.io",
    "coordination.k8s.io", "node.k8s.io", "discovery.k8s.io",
}


def kinds_in_use():
    found = set()
    for root in SOURCES:
        for f in sorted(root.rglob("*.yaml")):
            if "values" in f.name or "values" in f.parent.parts:
                continue
            for doc in yaml.safe_load_all(f.read_text()):
                if isinstance(doc, dict) and "apiVersion" in doc and "kind" in doc:
                    group, _, version = doc["apiVersion"].rpartition("/")
                    found.add((group, doc["kind"], version))
    return found


def schema_path(group, kind, version):
    # kubeconform's {{.Group}} is the part before the "/", so it's "v1" for core kinds
    return OUT / (group or version) / f"{kind.lower()}_{version}.json"


def fetch(url):
    with urllib.request.urlopen(url, timeout=60) as resp:
        return resp.read()


def builtin_url(group, kind, version):
    # yannh naming: deployment-apps-v1.json, networkpolicy-networking-v1.json, pod-v1.json
    prefix = f"-{group.split('.')[0]}" if group else ""
    return (f"https://raw.githubusercontent.com/yannh/kubernetes-json-schema/{YANNH_REF}/"
            f"{KUBERNETES_VERSION}-standalone-strict/{kind.lower()}{prefix}-{version}.json")


def write_minified(path, raw):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(json.loads(raw), separators=(",", ":"), sort_keys=True) + "\n")


def chaos_mesh_schemas(wanted):
    """Generate the Chaos Mesh schemas we use from the release's CRD bundle."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        (tmp / "crd.yaml").write_bytes(fetch(
            f"https://raw.githubusercontent.com/chaos-mesh/chaos-mesh/{CHAOS_MESH_VERSION}/manifests/crd.yaml"))
        (tmp / "o2j.py").write_bytes(fetch(
            f"https://raw.githubusercontent.com/yannh/kubeconform/{KUBECONFORM_VERSION}/scripts/openapi2jsonschema.py"))
        subprocess.run([sys.executable, "-I", "o2j.py", "crd.yaml"], cwd=tmp, check=True,
                       env={"FILENAME_FORMAT": "{kind}_{version}", "PATH": "/usr/bin:/bin"},
                       stdout=subprocess.DEVNULL)
        for group, kind, version in wanted:
            write_minified(schema_path(group, kind, version),
                           (tmp / f"{kind.lower()}_{version}.json").read_bytes())
            print(f"generated {group}/{kind} {version}")


def update(used):
    chaos = {k for k in used if k[0] == "chaos-mesh.org"}
    for group, kind, version in sorted(used - chaos):
        if group in BUILTIN_GROUPS:
            url = builtin_url(group, kind, version)
        else:
            url = (f"https://raw.githubusercontent.com/datreeio/CRDs-catalog/{DATREE_REF}/"
                   f"{group}/{kind.lower()}_{version}.json")
        write_minified(schema_path(group, kind, version), fetch(url))
        print(f"fetched   {group or 'core'}/{kind} {version}")
    if chaos:
        chaos_mesh_schemas(chaos)
    keep = {schema_path(*k) for k in used}
    for f in OUT.rglob("*.json"):
        if f not in keep:
            f.unlink()
            print(f"removed   {f.relative_to(REPO)} (no longer used)")


def check(used):
    missing = [k for k in sorted(used) if not schema_path(*k).is_file()]
    for group, kind, version in missing:
        print(f"::error::no vendored schema for {group or 'core'}/{kind} {version}: "
              f"run .github/scripts/vendor-schemas.py --update")
    stale = {f for f in OUT.rglob("*.json")} - {schema_path(*k) for k in used}
    for f in sorted(stale):
        print(f"::warning::unused schema {f.relative_to(REPO)}")
    if not missing:
        print(f"ok  {len(used)} kinds in use, all have a vendored schema")
    return 1 if missing else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--update", action="store_true")
    args = parser.parse_args()
    used = kinds_in_use()
    if args.update:
        update(used)
        return 0
    return check(used)


if __name__ == "__main__":
    sys.exit(main())
