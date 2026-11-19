# P2-1: Bootstrap the platform and get the first sync

> Roadmap: Phase 2, "Bootstrap + push to GitHub, root app syncing green" · Run on: your WSL shell, in the repo

**In this section you will learn** how a GitOps platform gets started: a small script installs
the few things that must exist before Argo CD can run, and from then on Argo CD installs
everything else from git. You'll create the `homelab` kind cluster, give Argo CD read access
to your private GitHub repo, and watch it install the whole platform by itself.

## Step 1: Free up memory
Prometheus, Kyverno and the rest need a few GB. Stop the kubeadm VMs and the old `lab` kind
cluster (nothing is deleted):
```bash
multipass stop --all
docker stop $(docker ps -q --filter label=io.x-k8s.kind.cluster=lab)
```

## Step 2: Read the bootstrap script before you run it
```bash
less bootstrap/bootstrap.sh
```
It does four things: creates the kind cluster, installs Cilium, installs Argo CD, and applies
the root app. Answer this before you continue: **why are Cilium and Argo CD installed by a
script, when everything else is installed by Argo CD?**

## Step 3: Run it
```bash
./bootstrap/bootstrap.sh
```
It takes 3–5 minutes. At the "Root app" step it says *Skipped: no git remote set yet*.
That's expected; you'll do that part by hand.

**Check:**
```bash
kubectl config current-context        # kind-homelab
kubectl get nodes                     # 3 nodes, all Ready
kubectl -n argocd get pods            # all Running
```

## Step 4: Give Argo CD read access to your repo
Your repo is private, so Argo CD needs credentials. A **deploy key** is an SSH key that has
access to one repo only, and it's read-only by default. That's the least access Argo CD
needs.
```bash
ssh-keygen -t ed25519 -f ~/.ssh/argocd-homelab -N "" -C argocd-homelab
gh repo deploy-key add ~/.ssh/argocd-homelab.pub --repo kasher9/k8s-homelab --title argocd-homelab
```
Now store the private key where Argo CD looks for repo credentials: a Secret in the `argocd`
namespace with a special label:
```bash
kubectl -n argocd create secret generic repo-homelab \
  --from-literal=type=git \
  --from-literal=url=git@github.com:kasher9/k8s-homelab.git \
  --from-file=sshPrivateKey=$HOME/.ssh/argocd-homelab
kubectl -n argocd label secret repo-homelab argocd.argoproj.io/secret-type=repository
```
This secret is created by hand on purpose. It's the one credential that can't come from git,
because Argo CD needs it to read git in the first place.

## Step 5: Point the manifests at your repo and push
```bash
./bootstrap/set-repo.sh git@github.com:kasher9/k8s-homelab.git
git diff
git commit -am "Point Argo CD at the homelab repo"
git push
```
**Check:** `git diff` showed exactly two files changing: `root-app.yaml` and `apps/platform.yaml`.

## Step 6: Apply the root app and watch
This is the last thing you'll ever `kubectl apply` by hand for this platform:
```bash
kubectl apply -f gitops/root-app.yaml
kubectl -n argocd get applications -w
```
Within a minute, six more Applications appear. Over the next 5–10 minutes they should all
reach `Synced` and `Healthy`.

## Step 7: Log in with the argocd CLI
In a second terminal:
```bash
kubectl -n argocd port-forward svc/argocd-server 8080:80
```
Back in the first:
```bash
argocd login localhost:8080 --plaintext --username admin \
  --password "$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
argocd app list
argocd app get platform
```
If an app is stuck `Degraded` or `OutOfSync`, `argocd app get <name>` shows the resource and
the error. Debug it before moving on; that's a useful exercise in itself. Ask Claude for a
hint if you're stuck.

**Check:** every app is `Synced` and `Healthy`, and `kubectl get ns` shows `team-a`, `team-b`,
`monitoring`, `kyverno` and `cert-manager`.

## Before you move on
1. Why are Cilium and Argo CD installed by a script instead of by Argo CD?
2. The Helm chart apps (cert-manager, Kyverno…) worked without any credentials, but
   `platform` needed the deploy key. Why?
3. `kube-prometheus-stack` uses `ServerSideApply=true`. Look up what problem that solves for
   large CRDs.
4. Why is a deploy key better than a personal access token here?

Tick the roadmap item once everything is green.
