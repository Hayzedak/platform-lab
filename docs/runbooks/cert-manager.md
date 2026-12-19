# cert-manager

## CertificateExpiringSoon

**What it means.** A Certificate expires in under 14 days. cert-manager renews 30 days before expiry
by default, so renewal has been failing for about two weeks.

**Diagnose**
```bash
kubectl -n <ns> describe certificate <name>
kubectl -n <ns> get certificaterequests,orders,challenges
kubectl -n cert-manager logs deploy/cert-manager --since=1h | grep -i <name>
```
Usual causes: ACME challenge can't be reached (DNS record, ingress, NetworkPolicy), Issuer
credentials expired, rate limits from Let's Encrypt.

**Mitigate.** Fix the challenge path, then force a renewal: `cmctl renew -n <ns> <name>`.

## CertificateNotReady

**What it means.** The Certificate's Ready condition has been False for 15 minutes (issuance or renewal failing).

**Diagnose / mitigate.** Same as above. Start from the newest CertificateRequest's status message.
