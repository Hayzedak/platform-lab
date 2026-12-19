# Security alerts

## CriticalImageVulnerabilities

**What it means.** Trivy Operator found fixable CRITICAL CVEs in an image that is running now.

**Diagnose**
```bash
kubectl -n <ns> get vulnerabilityreports -o wide
kubectl -n <ns> get vulnerabilityreport <name> -o json | jq '.report.vulnerabilities[] | select(.severity=="CRITICAL") | {vulnerabilityID, resource, installedVersion, fixedVersion}'
```

**Mitigate.** Bump the image (or the base image) to a version with the fix, merge, and let Argo CD roll it.
Upstream chart images: bump the chart. If no fix applies to how you use the package, record an
exception with an expiry date instead of ignoring the alert.

## KyvernoPolicyViolations

**What it means.** Audit-mode policies are failing in a namespace. Nothing is blocked yet.

**Diagnose**
```bash
kubectl -n <ns> get policyreports
kubectl -n <ns> get policyreport -o json | jq '.items[].results[] | select(.result=="fail") | {policy, message, resources}'
```

**Mitigate.** Fix the workload (pin the image tag, add requests/limits, set runAsNonRoot). If the
violation is legitimate (e.g. a node agent that must run as root), add a narrow PolicyException in
`gitops/manifests/policies/` with an owner and reason, plus a test case in `tests/policies/`.
