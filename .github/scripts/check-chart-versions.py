#!/usr/bin/env python3
"""Fail if a chart deployed to AKS by an ApplicationSet drifts from the version
the EKS Application in gitops/apps/<app>.yaml pins. One upgrade PR = both clouds."""
import pathlib
import sys

import yaml

root = pathlib.Path(__file__).resolve().parents[2] / "gitops"
errors = 0
for appset_file in sorted(root.glob("clusters/*/appsets/*.yaml")):
    appset = yaml.safe_load(appset_file.read_text())
    for gen in appset["spec"]["generators"]:
        for sub in gen.get("matrix", {}).get("generators", []):
            for el in sub.get("list", {}).get("elements", []):
                if "chart" not in el:
                    continue
                if el.get("cloudOnly"):
                    print(f"skip {el['app']:<26} {el['version']} (only on {el['cloudOnly']})")
                    continue
                app_file = root / "apps" / f"{el['app']}.yaml"
                app = yaml.safe_load(app_file.read_text())
                sources = app["spec"].get("sources") or [app["spec"]["source"]]
                eks = next((s for s in sources if s.get("chart") == el["chart"]), None)
                if eks is None:
                    print(f"::error file={appset_file}::{el['app']}: no chart {el['chart']} in {app_file}")
                    errors += 1
                elif str(eks["targetRevision"]) != str(el["version"]) or eks["repoURL"] != el["repoURL"]:
                    print(f"::error file={appset_file}::{el['app']}: AKS {el['repoURL']} {el['version']} "
                          f"!= EKS {eks['repoURL']} {eks['targetRevision']}")
                    errors += 1
                else:
                    print(f"ok  {el['app']:<26} {el['version']}")

# Values that must be identical on both clouds (no cloud-specific settings in them).
# Key path inside the EKS valuesObject == key path inside the AKS values file.
SAME_ON_BOTH = {
    "alloy": ("alloy", "configMap", "content"),  # the log + trace pipeline
    "kube-prometheus-stack": ("alertmanager", "config"),  # alert routing + Slack templates
}
for app_name, path in SAME_ON_BOTH.items():
    eks = yaml.safe_load((root / "apps" / f"{app_name}.yaml").read_text())
    eks = eks["spec"]["source"]["helm"]["valuesObject"]
    for values_file in sorted(root.glob(f"clusters/*/values/{app_name}.yaml")):
        other = yaml.safe_load(values_file.read_text())
        a, b = eks, other
        for key in path:
            a, b = a[key], b[key]
        if a != b:
            print(f"::error file={values_file}::{'.'.join(path)} differs from gitops/apps/{app_name}.yaml")
            errors += 1
        else:
            print(f"ok  {app_name:<26} {'.'.join(path)} same as EKS")

sys.exit(1 if errors else 0)
