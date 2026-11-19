# A4: Install a CNI and join the workers

> Workbook task A4 · Curriculum CA-7, SN-1 · Run on: `cp1`, then `w1` and `w2` · Needs: A3, and A2 on both workers

**In this section you will learn** what a CNI plugin does and how worker nodes join a
cluster. You'll install Cilium with Helm, watch `cp1` go `Ready`, join both workers with a
bootstrap token, and prove that a pod on one node can reach a pod on another.

## Step 1: Install Helm on cp1
```bash
sudo snap install helm --classic
helm version
```
**What it does:** installs Helm, the Kubernetes package manager, from the Snap store.
`--classic` lets the snap use the normal filesystem (for your kubeconfig) instead of being
sandboxed. `helm version` confirms it runs.

## Step 2: Install Cilium
A CNI plugin gives every pod an IP and connects pods across nodes. Kubernetes doesn't ship
one, which is why your node is `NotReady`. Install Cilium:
```bash
helm repo add cilium https://helm.cilium.io
helm install cilium cilium/cilium --version 1.20.4 \
  --namespace kube-system \
  --set ipam.mode=kubernetes \
  --set operator.replicas=1
```
**What it does:**
- `helm repo add` registers a chart repository under the short name `cilium`.
- `helm install <release> <repo>/<chart>` renders the chart's templates into Kubernetes
  manifests and applies them. The *release* name (`cilium`) is how Helm tracks this install
  for later upgrades or uninstalls.
- `--version` pins the chart version so you get the same result every time.
- `--namespace kube-system` installs it next to the other cluster components.
- `--set key=value` overrides one of the chart's default values. `operator.replicas=1`
  runs one copy of the Cilium operator instead of two, since a small lab doesn't need the
  second for redundancy.

`ipam.mode=kubernetes` tells Cilium to use the per-node pod ranges that kubeadm carved out
of `10.244.0.0/16`. Without it, Cilium uses its own default range.

**Check:**
```bash
kubectl -n kube-system rollout status ds/cilium
kubectl get nodes
kubectl -n kube-system get pods -l k8s-app=kube-dns
```
`rollout status ds/cilium` waits until the Cilium DaemonSet (one pod per node) is fully
running. `-l k8s-app=kube-dns` filters pods by label, which is how you find the CoreDNS pods.

`cp1` becomes `Ready` and CoreDNS becomes `Running`.

Now look at what Cilium put on the node:
```bash
ls /etc/cni/net.d/
```

## Step 3: Join the workers
The join command from A3 contains a **bootstrap token** that expires after 24 hours. If
you've lost it or it has expired, generate a new one on `cp1`:
```bash
kubeadm token create --print-join-command
```
**What it does:** creates a new bootstrap token and prints a complete, ready-to-run
`kubeadm join` command containing it.

Run the printed command with `sudo` on `w1`, then on `w2`:
```bash
multipass shell w1
sudo kubeadm join <cp1-ip>:6443 --token ... --discovery-token-ca-cert-hash sha256:...
```
**What it does:**
- `<cp1-ip>:6443` is the API server (6443 is its standard port).
- `--token` is the short-lived credential the new node uses to introduce itself.
- `--discovery-token-ca-cert-hash` is a fingerprint of the cluster's CA certificate that
  the node checks before trusting anything it's sent.
- The join then sets up the kubelet's config and credentials, and the kubelet registers the
  node with the API server.

**Check (on cp1):** `kubectl get nodes -o wide` shows all three `Ready` within a minute or two.

## Step 4: Prove pods can talk across nodes
Start one pod pinned to each worker. `nodeName` skips the scheduler and puts the pod
straight onto that node:
```bash
kubectl run pa --image=busybox:1.37 --overrides='{"spec":{"nodeName":"w1"}}' -- sleep 3600
kubectl run pb --image=busybox:1.37 --overrides='{"spec":{"nodeName":"w2"}}' -- sleep 3600
kubectl get pods -o wide
```
**What it does:**
- `kubectl run <name> --image=<image>` creates a single pod. `busybox` is a tiny image with
  basic tools like `ping`.
- `--overrides='{...}'` merges a bit of JSON into the pod spec that `run` generates; here it
  sets `spec.nodeName`.
- Everything after `--` is the container's command. `sleep 3600` keeps it alive for an hour
  (busybox exits immediately if given nothing to do).
- `get pods -o wide` shows each pod's IP and node.

Note `pb`'s IP, then ping it from `pa`:
```bash
kubectl exec pa -- ping -c3 <pb-ip>
```
**What it does:** `kubectl exec <pod> -- <command>` runs a command inside a running
container; here, 3 pings from `pa` (on `w1`) to `pb` (on `w2`).

**Check:** three replies. Clean up with `kubectl delete pod pa pb`.

## Step 5: Snapshot
From WSL: `multipass stop --all`, then snapshot each VM as `cluster-1.36`
(`for vm in cp1 w1 w2; do multipass snapshot $vm --name cluster-1.36; done`), then
`multipass start --all`. This is the snapshot you'll restore from most often.

## Before you move on
1. What did Cilium write into `/etc/cni/net.d/`? Which component reads that directory:
   the kubelet or containerd?
2. A bootstrap token lets a new node authenticate once. What does the
   `--discovery-token-ca-cert-hash` protect the *new node* against?
3. Look at `kubectl get node w1 -o jsonpath='{.spec.podCIDR}'`. Where did that range come
   from?

**Exam mode:** restore `cluster-1.36` on `w2` from before it joined (or `w2.prepped`) and
rejoin it without notes.
