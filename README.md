# platform-lab

A production-style, GitOps-driven Kubernetes platform on **AWS EKS** and **Azure AKS**, built the way I'd build one at work: everything in code, everything reviewed, nothing clicked in a console.

> Status: ✅ Phase 1 (foundations) · ✅ Phase 2 (GitOps + Gateway API) · ✅ Phase 3 (scaling & cost) · ✅ Phase 4 (observability) · ✅ Phase 5 (security) · ✅ Phase 6 (AKS) · 🚧 Phase 7 (reliability). See the [roadmap](#roadmap).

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
  argo -->|ApplicationSets · cloud=azure| aks
  eks --> obs[Prometheus · Grafana · Loki · Tempo]
  eks --> pol[Kyverno · Trivy Operator]
```

## Repository layout

```
terraform/
  aws/eks/          # VPC + EKS cluster (terraform-aws-modules), IRSA, add-ons
  azure/aks/        # VNet + AKS (CNI Overlay, Cilium, Entra RBAC, workload identity), Key Vault, Blob storage for Loki/Tempo, App Gateway for Containers
gitops/
  bootstrap/        # One-time Argo CD Helm install + values
  root.yaml         # App-of-apps: syncs projects/, apps/ and clusters/*/appsets/
  projects/         # AppProjects (guard-rails: allowed sources and destinations)
  repos/            # Argo CD repository registrations (e.g. OCI Helm registries)
  apps/             # One Argo CD Application per platform add-on or workload
  manifests/        # Plain manifests synced by apps/ (e.g. ClusterSecretStore)
  workloads/        # Application manifests (demo-app: HPA, PDB, probes, spread)
  clusters/aks/     # ApplicationSets (cluster generator, cloud=azure), AKS values + manifests
  chaos/            # Chaos Mesh experiments + SLO-guarded game day workflow (run on demand, not synced)
  examples/         # Usage examples, not synced
docs/runbooks/      # One runbook per alert family (linked from each alert's runbook_url)
docs/game-days/     # Game day template + plans
scripts/game-day/   # Game-day runner: load, steady state, SLO-guarded chaos, cleanup, report
.github/workflows/  # CI: fmt, validate, tflint, Trivy IaC scan, kubeconform, kyverno test, promtool/amtool
                    #     (actions pinned by commit SHA, tool downloads checksummed)
.github/renovate.json5 # Weekly dependency PRs: charts on both clouds in one PR, Terraform, actions, tools
tests/              # Kyverno policy tests, game-day runner tests, vendored kubeconform schemas
```

## Roadmap

| Phase | Scope | Status |
|---|---|---|
| 1. Foundations | VPC (3 AZ, private subnets, NAT), EKS, managed node group, IRSA / Pod Identity, Terraform CI | ✅ |
| 2. GitOps | Argo CD app-of-apps ✅, cert-manager ✅, AWS Load Balancer Controller ✅, External Secrets (AWS Secrets Manager) ✅, Gateway API on a shared ALB ✅ | ✅ |
| 3. Scaling & cost | Karpenter (spot + on-demand, consolidation, disruption budgets) ✅, metrics-server + HPA ✅, PodDisruptionBudgets ✅, OpenCost with cost-per-namespace rules and dashboard ✅ | ✅ |
| 4. Observability | kube-prometheus-stack (Prometheus, Alertmanager, Grafana) ✅, add-on ServiceMonitors ✅, Loki on S3 + Grafana Alloy ✅, Tempo on S3 + OTLP via Alloy ✅, platform alerts + burn-rate SLOs as code ✅, rules and Alertmanager routing checked with promtool/amtool in CI ✅ | ✅ |
| 5. Security | Kyverno policies (Audit, Deny for workloads, CLI-tested in CI), Trivy Operator, Pod Security Admission labels in Git, default-deny network policies | ✅ |
| 6. Multi-cloud | AKS with Terraform (CNI Overlay + Cilium, Entra ID RBAC, workload identity, Key Vault) ✅, hub-and-spoke Argo CD with ApplicationSets for AKS ✅, Loki/Tempo on Azure Blob with workload identity ✅, Gateway API on AKS with Application Gateway for Containers ✅ | ✅ |
| 7. Reliability | Chaos Mesh (namespace opt-in, security mode) ✅, experiments as code + SLO-guarded workflow ✅, runbooks linked from every alert ✅, game day template + first plan ✅, scripted game-day runner (SLO abort guard, auto cleanup, Markdown report, tested in CI without a cluster) ✅, first game day run | 🚧 |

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

#### Hand AKS to GitOps (hub and spoke)

Argo CD stays on EKS and deploys to AKS as a remote cluster. EKS keeps its own
Applications in `gitops/apps/`; any cluster registered with the label `cloud=azure`
gets the add-ons from `gitops/clusters/aks/appsets/` (cert-manager, External Secrets
with Key Vault, Kyverno + policies, kube-prometheus-stack, Loki + Tempo on Azure Blob,
Alloy, Trivy Operator, OpenCost, the ALB controller + a `public` Gateway on
Application Gateway for Containers, demo-app). The demo-app HTTPRoute is the same
file on both clouds: only the Gateway behind it differs. Alerting is shared too: the
same rules and SLOs, and the same Alertmanager routing to Slack (webhook from Key Vault),
with a `cluster` label on every alert so one channel serves both clouds. Chart versions
and the shared Alloy/Alertmanager config must match EKS; CI enforces it.

```bash
# 1. Put the Terraform outputs into Git
terraform -chdir=terraform/azure/aks output -raw external_secrets_client_id  # -> clusters/aks/values/external-secrets.yaml
terraform -chdir=terraform/azure/aks output -raw key_vault_uri               # -> clusters/aks/manifests/cluster-secret-store.yaml
terraform -chdir=terraform/azure/aks output -raw loki_client_id              # -> clusters/aks/values/loki.yaml
terraform -chdir=terraform/azure/aks output -raw tempo_client_id             # -> clusters/aks/values/tempo.yaml
terraform -chdir=terraform/azure/aks output -raw alb_controller_client_id    # -> clusters/aks/values/alb-controller.yaml
terraform -chdir=terraform/azure/aks output -raw agc_id                      # -> clusters/aks/manifests/gateway.yaml

# 2. Register the cluster in the EKS-hosted Argo CD (see gitops/examples/aks-cluster-secret.yaml)
argocd cluster add aks-platform-lab --name aks-platform-lab --label cloud=azure

# 3. Watch the ApplicationSets generate aks-platform-lab-* apps
argocd app list -l cloud=azure

# 4. Same app, second cloud
curl -s "http://$(terraform -chdir=terraform/azure/aks output -raw gateway_fqdn)/"
```
