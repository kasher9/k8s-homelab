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
**What it does:** opens an interactive shell inside `cp1` as the `ubuntu` user, which has
passwordless `sudo`. Your prompt changes to `ubuntu@cp1`; everything until you type `exit`
runs on the VM, not in WSL.

## Step 2: Turn off swap
The kubelet expects to be in charge of memory, and by default it refuses to start if swap
is on. Turn it off now, and comment it out of `/etc/fstab` so it stays off after a reboot:
```bash
sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab
```
**What it does:**
- `swapoff -a` disables every active swap device right now. It doesn't survive a reboot.
- `/etc/fstab` lists the filesystems (and swap) mounted at boot. The `sed` edits it in
  place (`-i`): `/ swap /` selects lines containing ` swap `, and `s/^/#/` replaces the
  start of each such line with `#`, turning it into a comment. Multipass cloud images
  usually have no swap at all, so this is often a no-op, but on real machines it matters.

**Check:** `free -h` shows `Swap: 0B`.

## Step 3: Load the kernel modules
Pods need two kernel modules. `overlay` lets containerd stack image layers. `br_netfilter`
makes bridged pod traffic go through iptables, which Services depend on. The file loads
them at every boot, and `modprobe` loads them now:
```bash
printf 'overlay\nbr_netfilter\n' | sudo tee /etc/modules-load.d/k8s.conf
sudo modprobe overlay && sudo modprobe br_netfilter
```
**What it does:**
- `printf 'overlay\nbr_netfilter\n'` prints the two module names, one per line (`\n` is a
  newline).
- `| sudo tee <file>` writes that text into the file as root. You can't use
  `sudo printf ... > file`, because the `>` redirect is done by your own (non-root) shell
  before `sudo` runs; `tee` is the usual workaround. It also echoes the text back to you.
- Files in `/etc/modules-load.d/` are read by systemd at boot, which loads each listed module.
- `modprobe <name>` loads a module into the running kernel immediately.

**Check:** `lsmod | grep -E 'overlay|br_netfilter'` lists both. (`lsmod` lists loaded
modules; `grep -E` matches either name.)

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
**What it does:**
- `<<EOF ... EOF` is a *heredoc*: the lines between the two `EOF` markers are fed to `tee`
  as its input, so this writes three lines into `/etc/sysctl.d/k8s.conf`.
- Each line is a *sysctl*, a kernel setting exposed as a file under `/proc/sys/`.
  `bridge-nf-call-iptables` / `ip6tables` send bridged IPv4/IPv6 traffic through iptables
  (these only exist once `br_netfilter` is loaded). `ip_forward` lets the kernel pass packets
  from one interface to another, like a router.
- `sysctl --system` re-reads every file in the sysctl config directories and applies them
  now. At boot this happens automatically.

**Check:** `sysctl net.ipv4.ip_forward` prints `= 1`.

## Step 5: Install containerd
The kubelet doesn't run containers itself. It asks a runtime over the CRI (Container
Runtime Interface). Install containerd and write its default config:
```bash
sudo apt-get update && sudo apt-get install -y containerd
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml >/dev/null
```
**What it does:**
- `apt-get update` refreshes the package lists; `install -y containerd` installs it,
  answering "yes" to the confirmation prompt.
- `mkdir -p` creates the directory, and doesn't complain if it already exists.
- `containerd config default` prints containerd's full built-in config. Ubuntu's package
  ships without a config file, so you save the defaults to edit them. `>/dev/null` throws
  away `tee`'s echo, since the config is long.

Next is the setting people most often miss. Ubuntu uses systemd to manage cgroups, and
containerd has to use the same cgroup driver as the kubelet:
```bash
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl restart containerd
```
**What it does:**
- *cgroups* are the kernel feature that limits a process's CPU and memory; containers are
  built on them. The `sed` swaps `false` for `true` on the `SystemdCgroup` line, so
  containerd asks systemd to create cgroups instead of writing to them directly.
- `systemctl restart` stops and starts containerd so it reads the changed config.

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
**What it does:**
- The first line installs the tools needed to fetch and verify a third-party repo over HTTPS.
- `curl -fsSL` downloads the repo's signing key: `-f` fails on HTTP errors instead of saving
  an error page, `-s` is silent, `-S` still shows errors, `-L` follows redirects.
- `gpg --dearmor` converts the key from text (ASCII-armored) to the binary format apt
  expects, and `-o` writes it to `/etc/apt/keyrings/`.
- The `echo ... | tee` line adds the repo to apt's sources. `signed-by=` tells apt to trust
  packages from this repo *only* if they're signed by that key.
- After another `apt-get update` (so apt sees the new repo), the three packages are
  installed: `kubelet` (the node agent that runs pods), `kubeadm` (sets up and upgrades the
  cluster) and `kubectl` (the CLI).
- `apt-mark hold` pins the packages at their current version.

`apt-mark hold` stops a routine `apt upgrade` from upgrading your cluster without you
deciding to.

**Check:**
- `kubeadm version -o short` shows `v1.36.x`
- `sudo crictl info` returns JSON (a warning about endpoints is fine). `crictl` is a CLI
  that talks to the runtime over the same CRI the kubelet uses, so this proves containerd
  answers.
- `systemctl status kubelet` shows `activating (auto-restart)`

## Step 7: Snapshot and repeat
```bash
exit
multipass stop cp1 && multipass snapshot cp1 --name prepped && multipass start cp1
```
**What it does:** `exit` leaves the VM shell and returns you to WSL. Then `cp1` is stopped,
snapshotted as `prepped` (so you can return to a prepared-but-not-initialised node), and
started again. Each `&&` only runs if the step before succeeded.

Then do steps 1–7 on `w1` and `w2` **without looking at this page**. That's the real test.

## Before you move on
1. The kubelet is crash-looping (`activating (auto-restart)`) and that's expected. Why?
   Hint: which file is it looking for that doesn't exist yet?
2. What goes wrong if containerd uses the `cgroupfs` driver but the kubelet uses `systemd`?

**Exam mode:** on `w2`, restore `w2.clean` and redo workbook A2 using only the
*"Installing kubeadm"* and *"Container Runtimes"* pages on kubernetes.io.
