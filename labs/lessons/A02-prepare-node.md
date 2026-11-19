# A2: Prepare a node for Kubernetes

> Workbook task A2 · Curriculum CA-2, CA-7 · Run on: every node, starting with `cp1`

**In this section you will learn** what a Linux machine needs before it can become a
Kubernetes node: swap off, two kernel modules, three network settings, a container
runtime, and the kubeadm tools. By the end, `cp1` will be ready for `kubeadm init`.
Repeating the same steps on `w1` and `w2` is your practice.

## Step 1: Get onto the node
```bash
multipass shell cp1
```

## Step 2: Turn off swap
The kubelet expects to be in charge of memory, and by default it refuses to start if swap
is on. Turn it off now, and comment it out of `/etc/fstab` so it stays off after a reboot:
```bash
sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab
```
**Check:** `free -h` shows `Swap: 0B`.

## Step 3: Load the kernel modules
Pods need two kernel modules. `overlay` lets containerd stack image layers. `br_netfilter`
makes bridged pod traffic go through iptables, which Services depend on. The file loads
them at every boot, and `modprobe` loads them now:
```bash
printf 'overlay\nbr_netfilter\n' | sudo tee /etc/modules-load.d/k8s.conf
sudo modprobe overlay && sudo modprobe br_netfilter
```
**Check:** `lsmod | grep -E 'overlay|br_netfilter'` lists both.

## Step 4: Allow the node to route pod traffic
By default Linux won't forward packets between interfaces, but a node has to move traffic
between pods and the network. Persist the settings, then apply them:
```bash
sudo tee /etc/sysctl.d/k8s.conf <<EOF
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sudo sysctl --system
```
**Check:** `sysctl net.ipv4.ip_forward` prints `= 1`.

## Step 5: Install containerd
The kubelet doesn't run containers itself. It asks a runtime over the CRI (Container
Runtime Interface). Install containerd and write its default config:
```bash
sudo apt-get update && sudo apt-get install -y containerd
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml >/dev/null
```
Next is the setting people most often miss. Ubuntu uses systemd to manage cgroups, and
containerd has to use the same cgroup driver as the kubelet:
```bash
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl restart containerd
```
**Check:** `grep SystemdCgroup /etc/containerd/config.toml` shows `true`, and
`systemctl is-active containerd` prints `active`.

## Step 6: Install kubeadm, kubelet and kubectl at v1.36
Use 1.36, one version behind the exam's 1.37, so you can practise an upgrade in A6. Each
Kubernetes minor version has its own apt repo, so add the 1.36 one:
```bash
sudo apt-get install -y apt-transport-https ca-certificates curl gpg
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /' | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update && sudo apt-get install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl
```
`apt-mark hold` stops a routine `apt upgrade` from upgrading your cluster without you
deciding to.

**Check:**
- `kubeadm version -o short` shows `v1.36.x`
- `sudo crictl info` returns JSON (a warning about endpoints is fine)
- `systemctl status kubelet` shows `activating (auto-restart)`

## Step 7: Snapshot and repeat
```bash
exit
multipass stop cp1 && multipass snapshot cp1 --name prepped && multipass start cp1
```
Then do steps 1–7 on `w1` and `w2` **without looking at this page**. That's the real test.

## Before you move on
1. The kubelet is crash-looping (`activating (auto-restart)`) and that's expected. Why?
   Hint: which file is it looking for that doesn't exist yet?
2. What goes wrong if containerd uses the `cgroupfs` driver but the kubelet uses `systemd`?

**Exam mode:** on `w2`, restore `w2.clean` and redo workbook A2 using only the
*"Installing kubeadm"* and *"Container Runtimes"* pages on kubernetes.io.
