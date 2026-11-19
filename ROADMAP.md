# Roadmap

Tick things off as you go. Each item is something worth mentioning in an interview.

## Phase 1: Cluster fundamentals (CKA core)
Learn each task with a [guided lesson](labs/lessons/README.md), then redo it in exam mode from the [CKA workbook](labs/cka-workbook/README.md). The items below are the milestones.

- [ ] Build a 3-node cluster with kubeadm on VMs ([guide](cluster/kubeadm/README.md))
- [ ] Install a CNI yourself and explain why pods were Pending/NotReady before it
- [ ] Upgrade the cluster one minor version (control plane, then workers)
- [ ] Back up etcd with `etcdctl snapshot save`, delete a namespace, restore it
- [ ] Drain a node, do maintenance, uncordon it
- [ ] Create a user with a client certificate + RBAC that can only read one namespace
- [ ] Do every drill in [labs/break-fix](labs/break-fix/README.md) in under 10 minutes each

## Phase 2: Platform (on kind first)
Each item has a [guided lesson](labs/lessons/README.md#phase-2-gitops-platform-on-kind) (P2-1 to P2-6).

- [ ] Bootstrap + push to GitHub, root app syncing green
- [ ] Expose Argo CD through a Gateway + HTTPRoute instead of port-forward
- [ ] cert-manager: self-signed ClusterIssuer, then a TLS cert on the Gateway
- [ ] Grafana: build one dashboard for a sample app; fire one alert on purpose
- [ ] Prove NetworkPolicies work: team-a pod cannot reach team-b (check with Hubble)
- [ ] Switch a Kyverno policy from Audit to Enforce once there are no violations
- [ ] Add secrets management (External Secrets or Sealed Secrets)
- [ ] Deploy a sample app per team via Argo CD, with HPA on CPU

## Phase 3: Production-like
- [ ] Terraform a managed cluster (EKS/GKE/AKS), point the same repo at it
- [ ] Move Cilium under Argo CD management
- [ ] Renovate bot to raise PRs for chart version bumps
- [ ] Write 3 incident write-ups in docs/incidents/
