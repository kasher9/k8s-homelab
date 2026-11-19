# A3: Bootstrap the control plane

> Workbook task A3 · Curriculum CA-3 · Run on: `cp1` · Needs: A2 done on `cp1`

**In this section you will learn** how `kubeadm init` turns a prepared machine into a
control plane: it generates certificates, writes static pod manifests for the API server,
scheduler, controller manager and etcd, and gives you an admin kubeconfig. You'll also see
why the new node shows `NotReady`, which is expected at this point.

## Step 1: Pick IP ranges that don't clash
A cluster uses three IP ranges, and **none of them may overlap**:

| Range | Yours | Used for |
|---|---|---|
| Node network | `10.97.0.0/24` | VM addresses (set by Multipass) |
| Pod CIDR | `10.244.0.0/16` | one IP per pod |
| Service CIDR | `172.20.0.0/16` | virtual IPs for Services |

kubeadm's default Service CIDR is `10.96.0.0/12`, which runs from `10.96.0.0` to
`10.111.255.255`. That includes your VM network, so you have to override it. Overlaps like
this are a classic cause of "some traffic randomly goes to the wrong place" bugs.

## Step 2: Run kubeadm init
On `cp1`, find its IP with `ip -4 -br addr show ens3` (or the interface `multipass list`
shows), then:
```bash
sudo kubeadm init \
  --kubernetes-version "$(kubeadm version -o short)" \
  --apiserver-advertise-address <cp1-ip> \
  --pod-network-cidr 10.244.0.0/16 \
  --service-cidr 172.20.0.0/16
```
`--kubernetes-version` pins the control plane to the kubeadm you installed, rather than
letting kubeadm look up the latest release online.

Read the output as it scrolls past. It names each phase (`preflight`, `certs`,
`kubeconfig`, `control-plane`, `etcd`, …), which matches what you'll explore in A5.
**Copy the `kubeadm join ...` line at the end into a note.** You'll need it in A4.

**Check:** the output ends with `Your Kubernetes control-plane has initialized successfully!`

## Step 3: Use kubectl as your normal user
kubeadm wrote an admin kubeconfig to `/etc/kubernetes/admin.conf`, owned by root. Copy it
to your user's default location:
```bash
mkdir -p $HOME/.kube
sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
```
**Check:** `kubectl get nodes` works without sudo.

## Step 4: Look at what's not working
```bash
kubectl get nodes
kubectl -n kube-system get pods -o wide
kubectl describe node cp1 | sed -n '/Conditions:/,/Addresses:/p'
kubectl describe node cp1 | grep -i taint -A2
```
You should see `cp1` as `NotReady` and both CoreDNS pods `Pending`. Read the `Ready`
condition's message carefully; it tells you exactly what's missing.

## Step 5 (optional): Reach the cluster from WSL
The exam makes you switch between clusters, so it helps to have both in one kubeconfig.
From your WSL shell:
```bash
multipass exec cp1 -- sudo cat /etc/kubernetes/admin.conf > ~/.kube/kubeadm.conf
KUBECONFIG=~/.kube/config:~/.kube/kubeadm.conf kubectl config view --flatten > /tmp/merged && mv /tmp/merged ~/.kube/config
kubectl config rename-context kubernetes-admin@kubernetes kubeadm
kubectl config get-contexts
```
Now `kubectl config use-context kubeadm` and `use-context kind-lab` switch between them.

## Before you move on
1. `cp1` is `NotReady`. Quote the condition message, then explain it in your own words.
2. CoreDNS is `Pending`, but the API server and etcd are `Running`. Why can those pods run
   when CoreDNS can't? Hint: how were they started, and do they need a pod network?
3. Which taint is on `cp1`, and what is it for?

**Exam mode:** restore `cp1.prepped` and redo workbook A3 using only the
*"Creating a cluster with kubeadm"* page.
