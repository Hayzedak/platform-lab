# Runbooks

One page per alert family. Every alert in `gitops/manifests/monitoring/rules-*.yaml`
has a section here. Each page follows the same shape: **what it means**,
**impact**, **diagnose**, **mitigate**, **follow up**.

| Alert | Severity | Runbook |
|---|---|---|
| DemoAppErrorBudgetBurnFast / Medium | critical (page) | [slo-burn-rate.md](slo-burn-rate.md) |
| DemoAppErrorBudgetBurnSlow | warning (ticket) | [slo-burn-rate.md](slo-burn-rate.md#slow-burn) |
| ArgoCDAppDegraded / ArgoCDAppOutOfSync | warning / info | [argocd.md](argocd.md) |
| KarpenterCloudProviderErrors / NodePoolNearLimit / SpotInterruptionsHigh | warning / info | [karpenter.md](karpenter.md) |
| CertificateExpiringSoon / CertificateNotReady | warning | [cert-manager.md](cert-manager.md) |
| ExternalSecretSyncFailing | warning | [external-secrets.md](external-secrets.md) |
| CriticalImageVulnerabilities / KyvernoPolicyViolations | warning / info | [security.md](security.md) |
| ClusterIdleCostHigh | info | [cost.md](cost.md) |

Before changing anything during an incident: check recent merges to `main`
(`git log --since=2h --oneline`) and the Argo CD history of the affected app.
In a GitOps cluster most incidents start with a commit, and the fastest
mitigation is usually `git revert` and let Argo CD sync.
