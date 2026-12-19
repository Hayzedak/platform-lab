# Cost

## ClusterIdleCostHigh

**What it means.** For 6 hours, more than half of what the nodes cost is not allocated to any
workload (`cluster:cost_idle:ratio > 0.5`, from OpenCost).

**Diagnose**
```bash
kubectl get nodes -L karpenter.sh/capacity-type,node.kubernetes.io/instance-type
kubectl top nodes
kubectl get nodeclaims -o wide
kubectl -n kube-system logs deploy/karpenter --since=1h | grep -i consolidat | tail
```
Grafana: dashboard "Cost by namespace (OpenCost)". Prometheus: `topk(5, namespace:cost_monthly_estimate:sum)`.

Usual causes: consolidation blocked (`karpenter.sh/do-not-disrupt` pods, PDBs with
`maxUnavailable: 0`, disruption budgets), oversized system node group, a recent load spike that left nodes behind.

**Mitigate.** Unblock consolidation, right-size requests, shrink the managed node group in
`terraform/aws/eks/main.tf`. Not urgent; track it as a FinOps task.
