# Argo CD

## ArgoCDAppDegraded

**What it means.** An Application's health has been `Degraded` or `Missing` for 10 minutes.

**Diagnose**
```bash
argocd app get <app> --show-operation        # which resource is unhealthy
kubectl -n argocd get application <app> -o jsonpath='{.status.resources}' | jq '.[] | select(.health.status!="Healthy")'
kubectl -n <namespace> describe <kind> <name>   # events usually say why
```
Common causes: pods in CrashLoopBackOff or Pending (no capacity, PSA or Kyverno denial),
a webhook timing out, a CRD that the app needs not installed yet.

**Mitigate.** Revert the commit that changed the app. For Pending pods see [karpenter.md](karpenter.md).
For admission denials: `kubectl get events -A --field-selector reason=FailedCreate`.

## ArgoCDAppOutOfSync

**What it means.** Live state has differed from Git for 30 minutes and auto-sync hasn't fixed it.

**Diagnose.** `argocd app diff <app>`. Typical causes: a failed sync (see `argocd app get <app>`),
a field mutated by another controller (HPA replicas, webhook caBundle, defaulted fields),
or a resource excluded by the AppProject.

**Mitigate.** Fix the manifest, or add an `ignoreDifferences` entry for fields legitimately owned
by another controller. Never fix it by hand in the cluster: self-heal will revert it.
