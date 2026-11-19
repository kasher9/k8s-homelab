# k8s-homelab

A Kubernetes platform built from scratch, managed with GitOps. Doubles as CKA prep
and as a portfolio of real platform-engineering work.

## What's in it

| Layer | Tool | Installed by |
|---|---|---|
| Cluster | kind (3 nodes) → kubeadm on VMs → managed (Terraform) | `bootstrap/` |
| Networking / NetworkPolicy | Cilium + Hubble | `bootstrap/` |
| GitOps | Argo CD, app-of-apps | `bootstrap/` |
| Ingress | Envoy Gateway (Gateway API) | Argo CD |
| TLS | cert-manager | Argo CD |
| Observability | kube-prometheus-stack, metrics-server | Argo CD |
| Policy | Kyverno (Audit mode) | Argo CD |
| Tenancy | Namespaces + quota + RBAC + default-deny | Argo CD (`gitops/platform`) |

## Quick start

```bash
./bootstrap/bootstrap.sh
```

Then push this repo to GitHub so Argo CD can read it:

```bash
./bootstrap/set-repo.sh https://github.com/<you>/k8s-homelab.git
git add -A && git commit -m "Initial platform" && git push -u origin main
kubectl apply -f gitops/root-app.yaml
```

From then on, change the cluster by changing git, not by running `kubectl apply`.

## Layout

```
bootstrap/        cluster + CNI + Argo CD (the only imperative step)
cluster/kind/     kind config for the local cluster
cluster/kubeadm/  notes for building a real cluster by hand (Phase 1)
gitops/apps/      one Argo CD Application per platform component
gitops/platform/  our own manifests: tenants, policies
labs/break-fix/   troubleshooting drills (CKA ~30% troubleshooting)
docs/incidents/   write-ups of things that broke and how they were fixed
ROADMAP.md        checklist of what to build next
```
