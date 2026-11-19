# Guided lessons

Each lesson walks you through one task in the [CKA workbook](../cka-workbook/README.md):
what you'll learn, the commands to run and why, a check after each step, and a few
questions to answer before you move on.

## How to use them

1. **Do the lesson.** Type the commands; don't paste. Read the "why" before each one.
2. **Answer the questions** at the end, out loud or in `docs/notes/`. Ask Claude to check
   your answers, or for a hint if you're stuck. The answers aren't written down on purpose.
3. **Redo it in exam mode.** Restore a VM snapshot and do the same workbook task again
   using only kubernetes.io/docs and `--help`. Being able to do it this way is what counts.

## Lessons

### Part A: Build a cluster by hand (Cluster Architecture, 25%)
| # | Lesson | You'll learn |
|---|---|---|
| A1 | [Infrastructure](A01-infrastructure.md) | Three VMs that can reach each other and the internet |
| A2 | [Prepare a node](A02-prepare-node.md) | Swap, kernel modules, sysctls, containerd, kubeadm |
| A3 | [Bootstrap the control plane](A03-kubeadm-init.md) | `kubeadm init`, kubeconfig, why the node is NotReady |
| A4 | [CNI and joining workers](A04-cni-and-join.md) | Installing Cilium, join tokens, pod-to-pod traffic |
| A5 | [Control plane tour](A05-control-plane-tour.md) | Static pods, certs, kubelet config, `crictl` |
| A6 | [Upgrade 1.36 → 1.37](A06-upgrade.md) | kubeadm upgrades with zero downtime, PodDisruptionBudgets |
| A7 | [Node maintenance](A07-drain.md) | cordon, drain and uncordon, and what drain refuses to do |
| A8 | [etcd backup and restore](A08-etcd-backup.md) | `etcdctl snapshot`, `etcdutl restore`, swapping the data dir |
| A9 | [RBAC and a human user](A09-rbac-users.md) | CSR API, kubeconfigs, Roles, ServiceAccounts |
| A10 | [HA control plane](A10-ha-control-plane.md) | etcd quorum, stacked vs external, control-plane endpoint |
| A11 | [Helm, Kustomize, CRDs](A11-helm-kustomize-crds.md) | Releases and rollbacks, overlays, operators |

### Parts B–E
| Part | Lesson | Weight |
|---|---|---|
| B | [Workloads & Scheduling](B-workloads.md) | 15% |
| C | [Services & Networking](C-networking.md) | 20% |
| D | [Storage](D-storage.md) | 10% |
| E | [Troubleshooting](E-troubleshooting.md) | 30% |

## Phase 2: GitOps platform (on kind)

These are about platform-engineering work rather than the exam. They use the `homelab` kind
cluster and the `gitops/` folder, so stop the kubeadm VMs first.

| # | Lesson | You'll learn |
|---|---|---|
| P2-1 | [Bootstrap and first sync](P2-01-bootstrap.md) | Bootstrapping, deploy keys, app-of-apps going green |
| P2-2 | [Working the GitOps way](P2-02-gitops-workflow.md) | Changes through git, drift and self-heal, pruning, `git revert` |
| P2-3 | [Gateway and TLS](P2-03-gateway-tls.md) | Your own CA with cert-manager, a shared Gateway, HTTPRoutes |
| P2-4 | [Observability](P2-04-observability.md) | A team app, ServiceMonitors, dashboards as code, alerts |
| P2-5 | [Prove the guardrails](P2-05-guardrails.md) | Hubble flow drops, Kyverno Audit to Enforce |
| P2-6 | [Secrets and scaling](P2-06-secrets-and-scaling.md) | Sealed Secrets, HPA with Argo CD, team-b on your own |

## Your cluster

| VM | Role | Size |
|---|---|---|
| `cp1` | control plane | 2 CPU / 3G |
| `w1`, `w2` | workers | 2 CPU / 2G |

The VMs are on the Multipass network `10.97.0.0/24`. Pods use `10.244.0.0/16`
and Services use `172.20.0.0/16` (see A3 for why these were picked).

Unless a lesson says otherwise, run `kubectl` commands on `cp1` (`multipass shell cp1`).
