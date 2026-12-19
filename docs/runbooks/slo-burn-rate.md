# demo-app error budget burn

SLO: 99.5% of demo-app SERVER spans succeed over 30 days (error budget 0.5%).
SLI: `traces_spanmetrics_calls_total` from Tempo's metrics generator.
Rules: `gitops/manifests/monitoring/rules-slo-demo-app.yaml`.

## Fast and medium burn (page)

**What it means.** `DemoAppErrorBudgetBurnFast`: error ratio above 7.2% (14.4x the
budget rate) over both 1h and 5m, so at this pace the month's budget is gone in about
2 days. `DemoAppErrorBudgetBurnMedium`: above 3% (6x) over 6h and 30m, budget gone in about 5 days.

**Impact.** Users are getting errors now.

**Diagnose**
1. Confirm in Grafana (Explore → Prometheus):
   `slo:sli_error:ratio_rate5m{slo="demo-app-availability"}` and `slo:error_budget:remaining_ratio`.
2. What changed? `argocd app history demo-app` and `git log --since=6h -- gitops/workloads/demo-app`.
3. Which pods and endpoints fail? Tempo: `{ resource.service.name = "demo-app" && status = error }`,
   then jump to logs from the trace (Loki derived field).
4. Pod health: `kubectl -n apps-demo get pods -o wide`, `kubectl -n apps-demo describe hpa demo-app`,
   `kubectl -n apps-demo get events --sort-by=.lastTimestamp | tail -20`.
5. Is a chaos experiment running? `kubectl -n apps-demo get podchaos,networkchaos,stresschaos,workflow`.

**Mitigate**
- Bad deploy: `git revert <sha> && git push` (Argo CD rolls back), or `argocd app rollback demo-app` and
  turn auto-sync back on afterwards.
- Chaos left running: `kubectl -n apps-demo delete workflow,podchaos,networkchaos,stresschaos --all`.
- Capacity: check `kubectl get nodeclaims` and the HPA max; raise `maxReplicas` if pinned at the ceiling.
- Dependency down: fail fast / serve degraded and say so in the incident channel.

**Follow up.** Postmortem if more than 10% of the monthly budget was spent. Apply the error budget
policy: if the budget is exhausted, freeze features for demo-app until it recovers.

## Slow burn

**What it means.** `DemoAppErrorBudgetBurnSlow`: error ratio above the budget rate (0.5%) over 3d and 6h.
Not urgent, but the SLO will be missed this month if nothing changes.

**Diagnose / mitigate.** Same queries over a 7d range. Look for a steady error class
(one endpoint, one status code, one node pool) rather than an incident. Open a ticket for this sprint.
