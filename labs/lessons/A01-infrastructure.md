# A1: Infrastructure

> Workbook task A1 · Curriculum CA-2 · Run on: your WSL shell

**In this section you will learn** how to set up the machines a cluster runs on: three
Ubuntu VMs that can reach each other and the internet. You already have `cp1` and `w1`,
so you'll add `w2`, check the network between all three, and take a clean snapshot you can
go back to whenever you break something.

## Step 1: Free up memory
The kind clusters take RAM the VMs will need. We'll start by stopping every kind container
(this doesn't delete them; `docker start` brings them back):
```bash
docker stop $(docker ps -q --filter label=io.x-k8s.kind.cluster)
```
**What it does:**
- `docker ps -q --filter label=io.x-k8s.kind.cluster` lists running containers, keeping only
  the ones kind created (kind labels every node container it makes). `-q` prints just the
  container IDs instead of the full table.
- `$( ... )` runs that inner command first and pastes its output in place, so `docker stop`
  receives the list of IDs. Each kind "node" is really one container, so this stops whole
  clusters.

**Check:** `free -h` shows several GB more available. (`free` reports memory; `-h` prints it
in human units like `Gi` instead of bytes.)

## Step 2: Make sure the VM network can forward traffic
Docker sets the iptables `FORWARD` policy to `DROP`, which silently blocks traffic on the
Multipass bridge. The unit file in this repo adds an allow rule at boot. Install it once:
```bash
sudo cp cluster/kubeadm/multipass-forward.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now multipass-forward
```
**What it does:**
- `cp ... /etc/systemd/system/` puts the unit file where systemd looks for admin-installed
  services. A unit file is a small config telling systemd what to run and when. Open
  `cluster/kubeadm/multipass-forward.service` to see it: it runs two `iptables -I FORWARD`
  commands that insert `ACCEPT` rules for traffic going in (`-i`) and out (`-o`) of the
  Multipass bridge interface `mpqemubrzone1`.
- `systemctl daemon-reload` makes systemd re-read its unit files so it notices the new one.
- `systemctl enable --now` does two things: `enable` makes it run at every boot (iptables
  rules don't survive a reboot on their own), and `--now` also starts it immediately.
- `&&` runs the second command only if the first succeeded.

**Check:** `sudo iptables -L FORWARD -n | head -5` shows two `ACCEPT` rules for
`mpqemubrzone1`. (`-L FORWARD` lists the rules in the FORWARD chain, `-n` shows raw IPs
instead of doing slow DNS lookups, and `head -5` keeps the first 5 lines, where inserted
rules end up.)

## Step 3: Create the missing worker
`cp1` and `w1` exist. Create `w2` the same size as `w1`:
```bash
multipass launch 24.04 --name w2 --cpus 2 --memory 2G --disk 15G \
  --cloud-init cluster/kubeadm/cloud-init.yaml
multipass start --all
multipass list
```
**What it does:**
- `multipass launch 24.04` downloads (once, then caches) an Ubuntu 24.04 cloud image and
  boots a new VM from it. `--name`, `--cpus`, `--memory` and `--disk` set its name and size;
  kubeadm needs at least 2 CPUs and about 2G of RAM per node.
- `--cloud-init <file>` hands the VM a config that cloud-init applies on first boot. Cloud
  images run cloud-init to set themselves up (hostname, SSH keys, packages). Ours only
  changes the apt mirror (see the gotcha below). Multipass waits for cloud-init to finish
  before `launch` returns, which is why a stuck cloud-init looks like a stuck launch.
- `\` at the end of a line continues the command on the next line.
- `multipass start --all` boots any VMs that are stopped (here, `cp1` and `w1`).
- `multipass list` shows each VM's state and IP address. Multipass only reports a VM as
  `Running` with an IP once it can SSH into it.

**Check:** all three are `Running` with a `10.97.0.x` address. Note the IPs down; you'll use
them a lot.

> **Gotcha: stuck at "Waiting for initialization".** This network can't reach
> `archive.ubuntu.com` over TCP, so cloud-init hangs on `apt-get update`. The `--cloud-init`
> file switches to the Azure mirror. A VM launched without it can get stuck half-booted
> (stuck in `Starting`, no IP or no SSH): recreate it with the flag rather than repair it.
> To debug: `multipass exec <vm> -- cloud-init status --long` (shows whether cloud-init is
> still running, done or failed), then `sudo tail /var/log/cloud-init-output.log` inside the
> VM (the last lines of cloud-init's output, so you can see which step it's stuck on).

## Step 4: Prove the network works
Each node must reach the others (for the API server, kubelet and pod traffic) and the
internet (for packages and images). Run these from your WSL shell, replacing the IPs:
```bash
multipass exec w1 -- ping -c2 <cp1-ip>
multipass exec w2 -- ping -c2 <w1-ip>
multipass exec cp1 -- curl -sI https://pkgs.k8s.io | head -1
```
**What it does:**
- `multipass exec <vm> -- <command>` runs a command inside the VM without opening a shell.
  Everything after `--` belongs to the command, not to multipass.
- `ping -c2 <ip>` sends 2 ICMP echo packets and stops (without `-c` it runs forever). A
  reply means the two VMs can reach each other across the bridge.
- `curl -sI https://pkgs.k8s.io` asks the Kubernetes package site for just its headers
  (`-I`), quietly (`-s`). This tests DNS, routing out through the host, and HTTPS in one go;
  you'll install kubeadm from this site in A2.
- `| head -1` keeps only the first line, the `HTTP/...` status. Note the pipe runs on your
  WSL side, not in the VM; it just trims the output multipass passes back.

**Check:** pings get replies and curl prints an `HTTP/` status line.

## Step 5: Snapshot
Multipass can only snapshot a stopped VM:
```bash
multipass stop --all
for vm in cp1 w1 w2; do multipass snapshot $vm --name clean; done
multipass start --all
```
**What it does:**
- `multipass stop --all` shuts down every VM cleanly, so the disk is in a consistent state.
- The `for` loop runs `multipass snapshot` once per VM, with `$vm` set to each name in turn.
  A snapshot records the VM's disk and settings at this moment under the name `clean`.
- `multipass start --all` boots them back up.

To roll back later: `multipass stop w1 && multipass restore w1.clean`. `restore` throws away
everything that changed on `w1` since the snapshot and puts its disk back to how it was.
Snapshots are referenced as `<vm>.<snapshot-name>`.

## Before you move on
1. If `w1` can't ping `cp1`, list the three layers it could be (VM, bridge, host) and one
   command that would rule each one in or out.
2. Why does Docker's `FORWARD DROP` affect VMs that have nothing to do with Docker? Hint:
   which kernel module makes bridged traffic go through iptables?

**Exam mode:** none needed for this one. The exam gives you machines that already work.
