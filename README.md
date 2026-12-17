# platform-lab

A production-style, GitOps-driven Kubernetes platform on **AWS EKS** and **Azure AKS**, built the way I'd build one at work: everything in code, everything reviewed, nothing clicked in a console.

> Status: ✅ Phase 1 (foundations) · ✅ Phase 2 (GitOps + Gateway API) · ✅ Phase 3 (scaling & cost) · ✅ Phase 4 (observability) · ✅ Phase 5 (security) · 🚧 Phase 6 (AKS). See the [roadmap](#roadmap).

## Architecture

```mermaid
flowchart LR
  dev[Engineer] -->|PR| gh[GitHub]
  gh -->|fmt / validate / tflint / trivy| ci[GitHub Actions]
  ci -->|OIDC, no static keys| aws[(AWS)]
  subgraph aws_vpc[VPC · 3 AZs]
    eks[EKS control plane]
    ng[Managed node group<br/>+ Karpenter]
  end
  aws --> aws_vpc
  ci -->|validate| az[(Azure)]
  subgraph az_vnet[VNet · 3 zones]
    aks[AKS · CNI Overlay + Cilium<br/>Entra ID RBAC · workload identity]
    kv[Key Vault]
  end
  az --> az_vnet
  gh -->|desired state| argo[ArgoCD]
  argo -->|sync| eks
  argo -.->|Phase 6| aks
  eks --> obs[Prometheus · Grafana · Loki · Tempo]
  eks --> pol[Kyverno · Trivy Operator]
```

## Repository layout

```
terraform/
  aws/eks/          # VPC + EKS cluster (terraform-aws-modules), IRSA, add-ons
  azure/aks/        # VNet + AKS (CNI Overlay, Cilium, Entra RBAC, workload identity), Key Vault
gitops/
  bootstrap/        # One-time Argo CD Helm install + values
  root.yaml         # App-of-apps: syncs projects/ and apps/
  projects/         # AppProjects (guard-rails: allowed sources and destinations)
  repos/            # Argo CD repository registrations (e.g. OCI Helm registries)
  apps/             # One Argo CD Application per platform add-on or workload
  manifests/        # Plain manifests synced by apps/ (e.g. ClusterSecretStore)
  workloads/        # Application manifests (demo-app: HPA, PDB, probes, spread)
  examples/         # Usage examples, not synced
.github/workflows/  # CI: fmt, validate, tflint, Trivy IaC scan
```

## Roadmap

| Phase | Scope | Status |
|---|---|---|
| 1. Foundations | VPC (3 AZ, private subnets, NAT), EKS, managed node group, IRSA / Pod Identity, Terraform CI | ✅ |
| 2. GitOps | Argo CD app-of-apps ✅, cert-manager ✅, AWS Load Balancer Controller ✅, External Secrets (AWS Secrets Manager) ✅, Gateway API on a shared ALB ✅ | ✅ |
| 3. Scaling & cost | Karpenter (spot + on-demand, consolidation, disruption budgets) ✅, metrics-server + HPA ✅, PodDisruptionBudgets ✅, OpenCost with cost-per-namespace rules and dashboard ✅ | ✅ |
| 4. Observability | kube-prometheus-stack (Prometheus, Alertmanager, Grafana) ✅, add-on ServiceMonitors ✅, Loki on S3 + Grafana Alloy ✅, Tempo on S3 + OTLP via Alloy ✅, platform alerts + burn-rate SLOs as code ✅ | ✅ |
| 5. Security | Kyverno policies (Audit, Deny for workloads, CLI-tested in CI), Trivy Operator, Pod Security Admission labels in Git, default-deny network policies | ✅ |
| 6. Multi-cloud | AKS with Terraform (CNI Overlay + Cilium, Entra ID RBAC, workload identity, Key Vault) ✅, shared GitOps repo with a per-cluster overlay | 🚧 |
| 7. Reliability | Chaos experiments (Chaos Mesh), runbooks, game days | ⏳ |

## Getting started

```bash
cd terraform/aws/eks
cp terraform.tfvars.example terraform.tfvars   # set region / names
terraform init
terraform plan
terraform apply                                  # creates billable resources
aws eks update-kubeconfig --name "$(terraform output -raw cluster_name)" --region "$(terraform output -raw region)"
kubectl get nodes

# Phase 2: hand the cluster to GitOps
cd ../../.. && ./gitops/bootstrap/install.sh
```

Tear down with `terraform destroy` when you're done. EKS costs about $0.10/hour for the control plane plus nodes and NAT.

### AKS

```bash
az login && export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"

# One-time remote state (then uncomment the backend "azurerm" block in versions.tf)
az group create -n rg-tfstate -l westeurope
az storage account create -n <globally-unique-name> -g rg-tfstate --sku Standard_LRS \
  --allow-blob-public-access false --min-tls-version TLS1_2
az storage container create -n tfstate --account-name <globally-unique-name> --auth-mode login

cd terraform/azure/aks
cp terraform.tfvars.example terraform.tfvars   # Entra admin group, your IP
terraform init && terraform apply
eval "$(terraform output -raw configure_kubectl)"   # Entra login, no local admin
kubectl get nodes -L platform-lab/pool
```

The Free tier control plane costs nothing; you pay for the nodes (2 system + 1 user by default).
