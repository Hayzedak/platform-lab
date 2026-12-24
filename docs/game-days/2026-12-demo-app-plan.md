# Game day: demo-app – first run (plan)

Based on [TEMPLATE.md](TEMPLATE.md). Experiments live in
[`gitops/chaos/demo-app/`](../../gitops/chaos/demo-app/); the combined run is
[`game-day-workflow.yaml`](../../gitops/chaos/demo-app/game-day-workflow.yaml).

## 1. Scope
- **Service / namespace:** demo-app / `apps-demo` (the only namespace annotated `chaos-mesh.org/inject=enabled`)
- **Environment:** platform-lab EKS (lab)
- **Window:** 60 minutes, business hours
- **Experiments:** pod-kill, network latency, CPU stress (in this order)

## 2. Roles
| Role | Responsibility |
|---|---|
| Game master | Starts the workflow, watches the SLO guard, calls abort |
| Observer | Grafana (SLO + Kubernetes dashboards), Tempo, Loki |
| On-call | Handles any alert using `docs/runbooks/` as if it were real |
| Scribe | Timeline below |

## 3. Steady state (record before starting)
| Signal | Query / dashboard | Normal value |
|---|---|---|
| 5m error ratio | `slo:sli_error:ratio_rate5m{slo="demo-app-availability"}` | < 0.5% |
| Error budget left | `slo:error_budget:remaining_ratio` | (note value) |
| Latency p99 | `histogram_quantile(0.99, sum by (le) (rate(traces_spanmetrics_latency_bucket{service="demo-app"}[5m])))` | (note value) |
| Ready replicas | `kube_deployment_status_replicas_available{namespace="apps-demo"}` | = HPA desired |
| Nodes in workloads pool | `kubectl get nodes -l platform-lab/pool=workloads` | (note value) |

Send steady load for the whole session from inside the cluster. `apps-demo` enforces Pod Security
"restricted", so the load pod needs a full security context:
```bash
kubectl -n apps-demo apply -f - <<'YAML'
apiVersion: v1
kind: Pod
metadata:
  name: load
  labels: {app.kubernetes.io/name: load}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 65532, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: load
      image: registry.k8s.io/e2e-test-images/agnhost:2.55
      command: ["/bin/sh", "-c", "while true; do wget -q -O /dev/null http://demo-app/hostname; sleep 0.05; done"]
      resources: {requests: {cpu: 50m, memory: 32Mi}, limits: {memory: 64Mi}}
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: ["ALL"]}}
YAML
```
The default-deny NetworkPolicy blocks this pod. For the session, add a temporary policy allowing
`app.kubernetes.io/name: load` → demo-app:8080 and egress to DNS, and delete both afterwards.
`scripts/game-day/run.sh` applies exactly this (pod + both policies) from
[`scripts/game-day/load.yaml`](../../scripts/game-day/load.yaml) and removes it afterwards.

## 4. Hypotheses
| # | Experiment | Hypothesis |
|---|---|---|
| H1 | pod-kill (one pod, no grace period) | Error ratio stays < 0.5%: readiness probe + PDB + ≥2 replicas absorb the loss; replacement Ready in < 30s |
| H2 | +200ms latency on 50% of pods for 5m | No errors; p99 rises by about 200ms; no SLO alert (latency isn't part of this SLI) |
| H3 | 90% CPU on all pods for 10m | HPA scales out within 2 minutes (target 60% of request); Karpenter adds a node if pods go Pending; no errors |

## 5. Abort criteria
- Automatic: the workflow's StatusCheck aborts if the 5m error ratio ≥ 7.2% (the fast-burn threshold) twice in a row.
- Manual: any page outside `apps-demo`, any node NotReady, or anyone says stop:
  `kubectl -n apps-demo delete workflow,podchaos,networkchaos,stresschaos --all`

## 6. Pre-flight checklist
- [ ] Chaos Mesh healthy: `kubectl -n chaos-mesh get pods`
- [ ] `kubectl -n apps-demo create token chaos-runner` works (dashboard login)
- [ ] Steady state recorded (section 3)
- [ ] Abort command tested on a dry run (create + delete `pod-kill.yaml`)
- [ ] Alert channel open

## 7. Run
The runner does the load, steady state, workflow, abort guard, cleanup and report in one go:
```bash
scripts/game-day/run.sh --context <eks-context>
# -> docs/game-days/<date>-demo-app-run.md (steady state, timeline, result); then fill in 8 and 9
```
It aborts on its own if the 5m error ratio is at or above 7.2% for two samples in a row (on top of
the workflow's StatusCheck), and always deletes the workflow, chaos objects and load, even on Ctrl-C.

By hand, if needed:
```bash
kubectl create -f gitops/chaos/demo-app/game-day-workflow.yaml
kubectl -n apps-demo get workflownodes -w
```

## 8. Observations (fill in on the day)
| Time (UTC) | Experiment | Expected | Observed | Alert fired? | Runbook useful? |
|---|---|---|---|---|---|
| | H1 pod-kill | no errors, new pod < 30s | | | |
| | H2 latency | p99 +~200ms, no errors | | | |
| | H3 CPU | HPA scale-out < 2m | | | |

## 9. Follow-up actions (fill in after)
| Action | Owner | Due |
|---|---|---|
| | | |

Known candidates to check on the day:
- Does the HPA react fast enough, or does `behavior.scaleUp` need tuning?
- Does killing a pod with `gracePeriod: 0` produce errors despite the preStop hook (the hook is skipped)?
- Does the latency show up in Tempo's service graph, and would a latency SLO have caught it?
