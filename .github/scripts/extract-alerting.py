#!/usr/bin/env python3
"""Write the alerting config in this repo to plain files that promtool and amtool
can check: one rules file per PrometheusRule, one Alertmanager config per cloud.
Usage: extract-alerting.py OUT_DIR"""
import pathlib
import sys

import yaml

repo = pathlib.Path(__file__).resolve().parents[2]
out = pathlib.Path(sys.argv[1])
(out / "rules").mkdir(parents=True, exist_ok=True)
(out / "alertmanager").mkdir(parents=True, exist_ok=True)

# PrometheusRule CRs -> plain Prometheus rule files (the CR's spec is the file)
for f in sorted((repo / "gitops").rglob("*.yaml")):
    for doc in yaml.safe_load_all(f.read_text()):
        if isinstance(doc, dict) and doc.get("kind") == "PrometheusRule":
            name = f"{doc['metadata']['name']}.yaml"
            (out / "rules" / name).write_text(yaml.safe_dump(doc["spec"], sort_keys=False))
            print(f"rules         {name:<34} <- {f.relative_to(repo)}")

# Alertmanager config from the EKS Application and the AKS values file
eks = yaml.safe_load((repo / "gitops/apps/kube-prometheus-stack.yaml").read_text())
configs = {
    "eks": eks["spec"]["source"]["helm"]["valuesObject"]["alertmanager"]["config"],
    "aks": yaml.safe_load((repo / "gitops/clusters/aks/values/kube-prometheus-stack.yaml").read_text())
    ["alertmanager"]["config"],
}
for cloud, cfg in configs.items():
    (out / "alertmanager" / f"{cloud}.yaml").write_text(yaml.safe_dump(cfg, sort_keys=False))
    print(f"alertmanager  {cloud}.yaml")
