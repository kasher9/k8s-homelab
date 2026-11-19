# P2-6: Secrets in git, autoscaling, and team-b on your own

> Roadmap: Phase 2, "Add secrets management" and "Deploy a sample app per team via Argo CD, with HPA on CPU" · Needs: P2-4

**In this section you will learn** how to keep secrets in git safely with Sealed Secrets,
how to autoscale an app that Argo CD manages without the two fighting each other, and
then you'll repeat the whole team-app setup for team-b without a guide.

## Part 1: Sealed Secrets

A normal Secret is only base64-encoded, so it can't go in git. Sealed Secrets solves this
with public-key encryption: you encrypt with the controller's public key, and only the
controller in the cluster holds the private key that decrypts it.

### Step 1: Install the controller through Argo CD
Create `gitops/apps/sealed-secrets.yaml`:
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: sealed-secrets
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://bitnami.github.io/sealed-secrets
    chart: sealed-secrets
    targetRevision: 2.22.0
    helm:
      valuesObject:
        fullnameOverride: sealed-secrets-controller   # the name kubeseal expects
  destination:
    server: https://kubernetes.default.svc
    namespace: kube-system
  syncPolicy:
    automated: { prune: true, selfHeal: true }
```
Push it, and install the `kubeseal` CLI:
```bash
curl -sL https://github.com/bitnami/sealed-secrets/releases/download/v0.41.2/kubeseal-0.41.2-linux-amd64.tar.gz | tar xz kubeseal
sudo install kubeseal /usr/local/bin/ && rm kubeseal
kubeseal --fetch-cert | head -2
```
**Check:** `--fetch-cert` prints the start of a certificate.

### Step 2: Seal a secret
podinfo shows a message from the `PODINFO_UI_MESSAGE` environment variable. Make that come
from a secret. Build the Secret locally without applying it, and pipe it straight into kubeseal:
```bash
kubectl -n team-a create secret generic podinfo-secret \
  --from-literal=PODINFO_UI_MESSAGE="hello from a sealed secret" \
  --dry-run=client -o yaml | kubeseal -o yaml > gitops/teams/team-a/podinfo-sealed.yaml
cat gitops/teams/team-a/podinfo-sealed.yaml
```
The value is now ciphertext and safe to commit.

### Step 3: Use it
Add `podinfo-sealed.yaml` to team-a's kustomization. In the podinfo container in
`podinfo.yaml`, add:
```yaml
        envFrom:
        - secretRef: { name: podinfo-secret }
```
Push.

**Check:**
```bash
kubectl -n team-a get sealedsecret,secret
kubectl -n team-a port-forward svc/podinfo 9898 & sleep 2; curl -s localhost:9898 | grep message; kill %1
```

### Step 4: Back up the key
If the cluster is rebuilt, a new controller gets a new key and **every sealed secret in git
becomes unreadable**. Back up the key somewhere outside git, such as a password manager:
```bash
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > ~/sealed-secrets-key.backup.yaml
chmod 600 ~/sealed-secrets-key.backup.yaml
```
Never commit this file.

## Part 2: Autoscaling under GitOps

### Step 5: Hand replicas over to the HPA
Right now git says `replicas: 2`. If an HPA scales podinfo to 5, Argo CD sees drift and
self-heals it back to 2, and the two keep fighting. The fix is to **remove `replicas:`** from
the Deployment in `podinfo.yaml` and let the HPA own it. Then create
`gitops/teams/team-a/hpa.yaml`:
```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: podinfo
spec:
  scaleTargetRef: { apiVersion: apps/v1, kind: Deployment, name: podinfo }
  minReplicas: 2
  maxReplicas: 5
  metrics:
  - type: Resource
    resource:
      name: cpu
      target: { type: Utilization, averageUtilization: 60 }
```
Add it to the kustomization and push.

### Step 6: Load it
```bash
for i in 1 2 3; do
  kubectl -n team-a run load$i --image=busybox:1.37 -- sh -c 'while true; do wget -qO- http://podinfo:9898 >/dev/null; done'
done
kubectl -n team-a get hpa podinfo -w
```
**Check:** replicas rise above 2, and `argocd app get team-a` stays `Synced` the whole time.
Then delete the load pods with `kubectl -n team-a delete pod load1 load2 load3`, and also
delete `traffic` if it's still running from P2-4.

## Part 3: team-b, on your own

Do this one without copying from team-a's files. Use the docs and your own memory:

- [ ] An Argo CD Application `team-b` watching `gitops/teams/team-b`
- [ ] podinfo in team-b, with a sealed secret setting a different message
- [ ] Reachable at `https://podinfo-b.homelab.lab` through the shared Gateway. Expect a
      timeout the first time, and work out which pods need to be let in.
- [ ] Scraped by Prometheus (remember what blocked it last time)
- [ ] An HPA, min 1, max 3
- [ ] Prove with Hubble that team-a still can't reach team-b's podinfo, but the Gateway can

When it all works, ask Claude to review the `team-b` folder.

## Before you move on
1. Try copying `podinfo-sealed.yaml` into team-b's folder, changing only `namespace:`. What
   happens and why? What does that protect against?
2. What's still sensitive in git even with Sealed Secrets? Think about the names of secrets
   and keys, and history.
3. Compare Sealed Secrets with External Secrets Operator. When would you pick each one at work?
4. Why did removing `replicas:` stop Argo CD and the HPA fighting? What's another way to do
   it, using Argo CD's `ignoreDifferences`?
