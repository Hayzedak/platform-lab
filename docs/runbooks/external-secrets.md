# External Secrets

Stores: `ClusterSecretStore aws-secrets-manager` (EKS, Pod Identity, only `platform-lab/*`
secrets) and `ClusterSecretStore azure-key-vault` (AKS, workload identity).

## ExternalSecretSyncFailing

**What it means.** An ExternalSecret has not been Ready for 15 minutes. The Kubernetes Secret is
stale (still holds the last good value) or missing (new apps can't start).

**Diagnose**
```bash
kubectl -n <ns> describe externalsecret <name>      # status message has the provider error
kubectl get clustersecretstore                      # STATUS should be Valid
kubectl -n external-secrets logs deploy/external-secrets --since=30m | grep -i <name>
```
Usual causes:
- Secret doesn't exist in AWS/Key Vault, or the key/property name is wrong.
- AWS: secret name outside `platform-lab/*` (IAM denies it by design).
- Azure: federated credential subject mismatch, or the identity lacks "Key Vault Secrets User".

**Mitigate.** Create or fix the secret in the provider, then force a refresh:
`kubectl -n <ns> annotate externalsecret <name> force-sync=$(date +%s) --overwrite`.
