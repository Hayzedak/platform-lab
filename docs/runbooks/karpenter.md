# Karpenter

Controller: `kube-system/karpenter`. Config: `gitops/manifests/karpenter` (NodePool, EC2NodeClass).

## KarpenterCloudProviderErrors

**What it means.** Sustained errors from EC2/IAM API calls.

**Diagnose**
```bash
kubectl -n kube-system logs deploy/karpenter --since=30m | grep -i error | tail -20
kubectl get nodeclaims -o wide
kubectl describe nodeclaim <name>             # Launched / Registered conditions
```
Usual causes: `InsufficientInstanceCapacity` (spot pool empty for those types/AZs),
`VcpuLimitExceeded` (account quota), `UnauthorizedOperation` (IAM policy drift), subnet IP exhaustion.

**Mitigate.** Widen the instance families or sizes in the NodePool requirements, allow on-demand
(`karpenter.sh/capacity-type`), request a quota increase, or fix the IAM role in
`terraform/aws/eks/karpenter.tf`.

## KarpenterNodePoolNearLimit

**What it means.** A NodePool is above 90% of its `spec.limits.cpu`. At 100%, new pods stay Pending.

**Mitigate.** Find what is scaling (`kubectl top pods -A --sort-by=cpu | head`). If it's legitimate,
raise the limit in Git. The limit is a cost guardrail, so raise it deliberately.

## KarpenterSpotInterruptionsHigh

**What it means.** More than 10 spot interruption notices in an hour (from the SQS queue `Karpenter-platform-lab`).

**Mitigate.** Increase instance diversity (more families, sizes and AZs), or move critical workloads to
on-demand with a node selector. Check that PDBs let pods drain within the 2-minute notice.
