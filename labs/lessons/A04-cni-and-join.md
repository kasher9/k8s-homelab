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
`ipam.mode=kubernetes` tells Cilium to use the per-node pod ranges that kubeadm carved out
of `10.244.0.0/16`. Without it, Cilium uses its own default range.

**Check:**
```bash
kubectl -n kube-system rollout status ds/cilium
kubectl get nodes
kubectl -n kube-system get pods -l k8s-app=kube-dns
```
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
Run the printed command with `sudo` on `w1`, then on `w2`:
```bash
multipass shell w1
sudo kubeadm join <cp1-ip>:6443 --token ... --discovery-token-ca-cert-hash sha256:...
```
**Check (on cp1):** `kubectl get nodes -o wide` shows all three `Ready` within a minute or two.

## Step 4: Prove pods can talk across nodes
Start one pod pinned to each worker. `nodeName` skips the scheduler and puts the pod
straight onto that node:
```bash
kubectl run pa --image=busybox:1.37 --overrides='{"spec":{"nodeName":"w1"}}' -- sleep 3600
kubectl run pb --image=busybox:1.37 --overrides='{"spec":{"nodeName":"w2"}}' -- sleep 3600
kubectl get pods -o wide
```
Note `pb`'s IP, then ping it from `pa`:
```bash
kubectl exec pa -- ping -c3 <pb-ip>
```
**Check:** three replies. Clean up with `kubectl delete pod pa pb`.

## Step 5: Snapshot
From WSL: `multipass stop --all`, then snapshot each VM as `cluster-1.36`. This is the
snapshot you'll restore from most often.

## Before you move on
1. What did Cilium write into `/etc/cni/net.d/`? Which component reads that directory:
   the kubelet or containerd?
2. A bootstrap token lets a new node authenticate once. What does the
   `--discovery-token-ca-cert-hash` protect the *new node* against?
3. Look at `kubectl get node w1 -o jsonpath='{.spec.podCIDR}'`. Where did that range come
   from?

**Exam mode:** restore `cluster-1.36` on `w2` from before it joined (or `w2.prepped`) and
rejoin it without notes.
