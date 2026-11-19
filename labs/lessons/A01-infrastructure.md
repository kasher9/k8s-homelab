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
**Check:** `free -h` shows several GB more available.

## Step 2: Make sure the VM network can forward traffic
Docker sets the iptables `FORWARD` policy to `DROP`, which silently blocks traffic on the
Multipass bridge. The unit file in this repo adds an allow rule at boot. Install it once:
```bash
sudo cp cluster/kubeadm/multipass-forward.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now multipass-forward
```
**Check:** `sudo iptables -L FORWARD -n | head -5` shows two `ACCEPT` rules for `mpqemubrzone1`.

## Step 3: Create the missing worker
`cp1` and `w1` exist. Create `w2` the same size as `w1`:
```bash
multipass launch 24.04 --name w2 --cpus 2 --memory 2G --disk 15G
multipass start --all
multipass list
```
**Check:** all three are `Running` with a `10.97.0.x` address. Note the IPs down; you'll use
them a lot.

## Step 4: Prove the network works
Each node must reach the others (for the API server, kubelet and pod traffic) and the
internet (for packages and images). Run these from your WSL shell, replacing the IPs:
```bash
multipass exec w1 -- ping -c2 <cp1-ip>
multipass exec w2 -- ping -c2 <w1-ip>
multipass exec cp1 -- curl -sI https://pkgs.k8s.io | head -1
```
**Check:** pings get replies and curl prints an `HTTP/` status line.

## Step 5: Snapshot
Multipass can only snapshot a stopped VM:
```bash
multipass stop --all
for vm in cp1 w1 w2; do multipass snapshot $vm --name clean; done
multipass start --all
```
To roll back later: `multipass stop w1 && multipass restore w1.clean`.

## Before you move on
1. If `w1` can't ping `cp1`, list the three layers it could be (VM, bridge, host) and one
   command that would rule each one in or out.
2. Why does Docker's `FORWARD DROP` affect VMs that have nothing to do with Docker? Hint:
   which kernel module makes bridged traffic go through iptables?

**Exam mode:** none needed for this one. The exam gives you machines that already work.
