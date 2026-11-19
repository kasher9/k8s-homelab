# A6: Upgrade the cluster from 1.36 to 1.37

> Workbook task A6 · Curriculum CA-4 · Run on: `cp1`, then each worker · Needs: A4 (snapshot `cluster-1.36` first)

**In this section you will learn** the kubeadm upgrade order: control plane first, then
workers one at a time, each one drained before its kubelet is upgraded. You'll also use a
PodDisruptionBudget so a test app keeps running throughout, which is how you'd do this in
production.

The order is always the same:

| On | 1. kubeadm | 2. upgrade | 3. drain | 4. kubelet + kubectl | 5. uncordon |
|---|---|---|---|---|---|
| `cp1` | apt | `kubeadm upgrade apply` | yes | apt + restart | yes |
| each worker | apt | `kubeadm upgrade node` | yes (from cp1) | apt + restart | yes (from cp1) |

## Step 1: Start a canary app and protect it
```bash
kubectl create deployment canary --image=nginx:1.27 --replicas=3
kubectl create pdb canary --selector=app=canary --min-available=2
```
A PodDisruptionBudget (PDB) tells `kubectl drain` it may not evict a pod if that would leave
fewer than 2 canary pods available. Drain waits for a replacement pod instead.

In a second terminal, keep this running for the whole lesson:
```bash
kubectl get deploy canary -w
```
**Check:** `AVAILABLE` never drops below 2.

## Step 2: Point apt at the 1.37 repo (cp1)
Each minor version has its own repo, so change the URL and see which patch versions exist:
```bash
sudo sed -i 's/v1.36/v1.37/' /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update
apt-cache madison kubeadm | head -3
```
Pick the newest `1.37.x`. Below, replace `1.37.X` with it.

## Step 3: Upgrade kubeadm, then plan
```bash
sudo apt-mark unhold kubeadm
sudo apt-get install -y kubeadm='1.37.X-*'
sudo apt-mark hold kubeadm
sudo kubeadm upgrade plan
```
`upgrade plan` checks the cluster can be upgraded and shows what will change. Read it.

## Step 4: Upgrade the control plane components
```bash
sudo kubeadm upgrade apply v1.37.X
```
This rewrites the static pod manifests and renews certificates. **Check:**
`kubectl version` shows the server at v1.37, while `kubectl get nodes` still shows `cp1`
at v1.36. That column is the kubelet's version, which you haven't upgraded yet.

## Step 5: Upgrade the kubelet on cp1
```bash
kubectl drain cp1 --ignore-daemonsets
sudo apt-mark unhold kubelet kubectl
sudo apt-get install -y kubelet='1.37.X-*' kubectl='1.37.X-*'
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload && sudo systemctl restart kubelet
kubectl uncordon cp1
```
**Check:** `kubectl get nodes` shows `cp1` at v1.37 and `Ready`.

## Step 6: Upgrade each worker, one at a time
On `w1`, do steps 2 and 3 (but **not** `upgrade plan`), then:
```bash
sudo kubeadm upgrade node
```
From `cp1`:
```bash
kubectl drain w1 --ignore-daemonsets --delete-emptydir-data
```
Watch the other terminal. Drain evicts canary pods only as fast as the PDB allows.

Back on `w1`, upgrade kubelet and kubectl as in step 5 and restart the kubelet. Then from
`cp1`: `kubectl uncordon w1`.

Repeat for `w2`.

**Check:** all three nodes show v1.37, and canary `AVAILABLE` never went below 2.
Snapshot all VMs as `cluster-1.37`.

## Before you move on
1. Why upgrade kubeadm before the kubelet, and the control plane before workers? Look up
   the *version skew policy* to back up your answer.
2. What does `kubeadm upgrade node` do on a worker? Why doesn't a worker need
   `upgrade apply`?
3. What would have happened to canary without the PDB, if both of a worker's pods were
   evicted at once?
4. Why `systemctl daemon-reload` before restarting the kubelet?

**Exam mode:** restore `cluster-1.36` and redo workbook A6 using only the
*"Upgrading kubeadm clusters"* page.
