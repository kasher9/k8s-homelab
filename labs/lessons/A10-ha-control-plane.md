# A10: Highly available control plane (on paper)

> Workbook task A10 · Curriculum CA-5 · Output: `docs/notes/ha.md`

**In this section you will learn** how a production cluster survives losing a control plane
node: several API servers behind one stable address, and an etcd cluster that keeps working
as long as a majority of its members are up. You don't have the RAM for three control
planes, so you'll write it up instead. The exam can still ask about it.

## Step 1: Read
On kubernetes.io, read these two pages:
- *"Options for Highly Available Topology"*
- *"Creating Highly Available Clusters with kubeadm"*

## Step 2: Draw the two topologies
In `docs/notes/ha.md`, draw both topologies as ASCII or Mermaid diagrams. Start from this
outline and fill in the gaps:
```
            clients / kubelets
                   │
        ┌──── load balancer :6443 ────┐
        │            │                │
    cp1 (api)    cp2 (api)        cp3 (api)
    etcd?        etcd?            etcd?        ← stacked: etcd here
                                               ← external: where?
```
Under each diagram, write one advantage and one drawback.

## Step 3: Work out quorum
etcd needs a majority of its members (a *quorum*) to accept writes. Fill in this table
yourself:

| etcd members | Quorum needed | Failures tolerated |
|---|---|---|
| 1 | | |
| 2 | | |
| 3 | | |
| 4 | | |
| 5 | | |

Then write one sentence explaining why 2 members is *worse* than 1, and why clusters use
odd numbers.

## Step 4: The kubeadm flags
Write down what each of these does, and when you have to set it:
```bash
sudo kubeadm init --control-plane-endpoint "k8s-api.lab:6443" --upload-certs ...
sudo kubeadm join k8s-api.lab:6443 --control-plane --certificate-key <key> ...
```
Your cluster was built **without** `--control-plane-endpoint`. Explain what that means for
adding `cp2` later.

## Optional: build it
If you can spare ~6 GB, add `cp2` and `cp3` (2 CPU / 2G each), put HAProxy on a fourth
small VM in front of them, and build a new cluster with the flags above. Then stop `cp1`
and show `kubectl get nodes` still works.

## Before you move on
Ask Claude to review `docs/notes/ha.md`. Expect follow-up questions.
