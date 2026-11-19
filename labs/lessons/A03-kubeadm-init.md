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

(The number after the `/` is how many leading bits are fixed. `/24` fixes the first three
octets, so 256 addresses; `/16` fixes two, so 65,536; `/12` fixes 12 bits, so about a million.)

## Step 2: Run kubeadm init
Get onto `cp1` from your WSL shell. Steps 2–4 all run there:
```bash
multipass shell cp1
```
**What it does:** opens a shell inside `cp1` as the `ubuntu` user (see A2 Step 1). Your
prompt changes to `ubuntu@cp1`.

On `cp1`, find its IP with `ip -4 -br addr show ens3` (or the interface `multipass list`
shows), then:
```bash
sudo kubeadm init \
  --kubernetes-version "$(kubeadm version -o short)" \
  --apiserver-advertise-address <cp1-ip> \
  --pod-network-cidr 10.244.0.0/16 \
  --service-cidr 172.20.0.0/16
```
**What it does:**
- `ip -4 -br addr show ens3` shows the IPv4 address (`-4`) of interface `ens3` in a brief,
  one-line format (`-br`).
- `kubeadm init` creates the control plane on this machine, in phases.
- `--kubernetes-version "$(kubeadm version -o short)"`: the inner command prints your
  kubeadm's version (e.g. `v1.36.2`) and that becomes the value.
- `--apiserver-advertise-address` is the IP the API server listens on and tells other nodes
  to use. Without it kubeadm guesses from the default route, which can pick the wrong
  interface on multi-NIC machines.
- `--pod-network-cidr` reserves the pod range and hands each node a slice of it.
- `--service-cidr` overrides the default range from Step 1.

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
**What it does:**
- A *kubeconfig* holds the API server address, its CA certificate and your credentials.
  `kubectl` reads `~/.kube/config` by default.
- `cp` needs `sudo` because the source file is readable only by root, so the copy is
  owned by root too.
- `chown $(id -u):$(id -g)` hands the copy to you: `id -u` and `id -g` print your user and
  group IDs, so this works whatever your username is.

**Check:** `kubectl get nodes` works without sudo.

## Step 4: Look at what's not working
```bash
kubectl get nodes
kubectl -n kube-system get pods -o wide
kubectl describe node cp1 | sed -n '/Conditions:/,/Addresses:/p'
kubectl describe node cp1 | grep -i taint -A2
```
**What it does:**
- `get nodes` lists nodes and their status.
- `-n kube-system get pods -o wide` lists pods in the `kube-system` namespace (where
  cluster components live); `-o wide` adds the pod IP and the node each pod is on.
- `describe node` prints a long report on the node. The `sed -n '/A/,/B/p'` trims it to
  the lines from `Conditions:` through `Addresses:`; `-n` stops `sed` printing everything
  else, and `p` prints the matching range.
- `grep -i taint -A2` finds the `Taints:` line (case-insensitive) and prints 2 lines
  after it, in case there are several.

You should see `cp1` as `NotReady` and both CoreDNS pods `Pending`. Read the `Ready`
condition's message carefully; it tells you exactly what's missing.

## Step 5 (optional): Reach the cluster from WSL
The exam makes you switch between clusters, so it helps to have both in one kubeconfig.
`exit` the `cp1` shell first, then from your WSL shell:
```bash
multipass exec cp1 -- sudo cat /etc/kubernetes/admin.conf > ~/.kube/kubeadm.conf
KUBECONFIG=~/.kube/config:~/.kube/kubeadm.conf kubectl config view --flatten > /tmp/merged && mv /tmp/merged ~/.kube/config
kubectl config rename-context kubernetes-admin@kubernetes kubeadm
kubectl config get-contexts
```
**What it does:**
- Line 1 prints the admin kubeconfig inside `cp1` and the `>` (run by your WSL shell) saves
  it to a file on WSL.
- `KUBECONFIG=a:b` set before a command applies only to that command. It tells kubectl to
  load both files and merge them. `config view --flatten` prints the merged result with
  certificates embedded inline instead of as file paths, so it's self-contained.
- It's written to `/tmp/merged` first and then moved over `~/.kube/config`. Redirecting
  straight into `~/.kube/config` would empty that file before kubectl had read it.
- A *context* is a named pair of cluster + user. `rename-context` gives kubeadm's long
  default name a short one, and `get-contexts` lists them all (`*` marks the current one).

Now `kubectl config use-context kubeadm` and `use-context kind-lab` switch between them.

## Before you move on
1. `cp1` is `NotReady`. Quote the condition message, then explain it in your own words.
2. CoreDNS is `Pending`, but the API server and etcd are `Running`. Why can those pods run
   when CoreDNS can't? Hint: how were they started, and do they need a pod network?
3. Which taint is on `cp1`, and what is it for?

**Exam mode:** restore `cp1.prepped` and redo workbook A3 using only the
*"Creating a cluster with kubeadm"* page.
