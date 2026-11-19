# A8: etcd backup and restore

> Workbook task A8 · Curriculum CA-4 · Run on: `cp1` · Snapshot your VMs first

**In this section you will learn** how to back up all of a cluster's state (it lives in
etcd) and restore it. You'll take a snapshot, create a namespace, then restore so the
cluster goes back to before the namespace existed. This lesson deliberately takes the
cluster down for a minute, so snapshot the VMs before you start.

## Step 1: Get etcdctl and etcdutl
The tools should match your etcd server's version. Find it from the static pod's image:
```bash
kubectl -n kube-system get pod etcd-cp1 -o jsonpath='{.spec.containers[0].image}'; echo
```
**What it does:** `-o jsonpath='{...}'` prints a single field from the pod object instead of
the whole thing. `.spec.containers[0].image` is the image of the first container, whose tag
is the etcd version. jsonpath output has no trailing newline, so `; echo` adds one to keep
your prompt on its own line.

The tag looks like `3.6.X-0`. Set `ETCD_VER` to `v3.6.X` and download the release:
```bash
ETCD_VER=v3.6.X
curl -sL https://github.com/etcd-io/etcd/releases/download/${ETCD_VER}/etcd-${ETCD_VER}-linux-amd64.tar.gz | tar xz
sudo mv etcd-${ETCD_VER}-linux-amd64/etcd{ctl,utl} /usr/local/bin/
etcdctl version
```
**What it does:**
- `ETCD_VER=...` sets a shell variable; `${ETCD_VER}` inserts its value.
- `curl -sL` downloads the release archive (silently, following GitHub's redirect), and
  `tar xz` extracts it from the pipe: `x` extract, `z` it's gzip-compressed. It creates a
  directory named after the release.
- `etcd{ctl,utl}` is *brace expansion*: the shell turns it into `etcdctl etcdutl`, so both
  binaries are moved into `/usr/local/bin/`, which is on your `PATH`.

`etcdctl` talks to a running etcd over the network. `etcdutl` works on data files directly,
which is what you need for a restore.

## Step 2: Take a snapshot
etcd only accepts clients with a certificate signed by the etcd CA. In A5 you saw which
files the API server uses for this; you'll use the same kind of files here:
```bash
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /opt/etcd-backup.db
sudo etcdutl snapshot status /opt/etcd-backup.db -w table
```
**What it does:**
- `--endpoints` is etcd's client address (2379 is its client port; it listens on the node's
  loopback as well as its IP).
- `--cacert` is the CA used to verify etcd's certificate; `--cert` and `--key` are the
  certificate and private key `etcdctl` presents to prove who it is.
- `snapshot save` streams a point-in-time copy of the whole database to the file.
- `sudo` is needed because the key files are readable only by root.
- `etcdutl snapshot status` reads the file and reports on it; `-w table` formats the
  output as a table.

**Check:** the status table shows a revision number and a key count.

## Step 3: Make a change you'll undo
```bash
kubectl create namespace oops
kubectl get ns oops
```
**What it does:** creates a namespace after the snapshot was taken, then confirms it
exists. If the restore works, it'll be gone.

## Step 4: Restore into a new data directory
`etcdutl` writes the snapshot out as a fresh data directory. Never restore over the live
one:
```bash
sudo etcdutl snapshot restore /opt/etcd-backup.db --data-dir /var/lib/etcd-restore
```
**What it does:** builds a complete etcd data directory from the snapshot at the path given
by `--data-dir`. Nothing is running from it yet; etcd is still using `/var/lib/etcd`.

## Step 5: Point etcd at the restored data
etcd is a static pod, so you change its manifest. Back it up outside the manifests
directory first:
```bash
sudo cp /etc/kubernetes/manifests/etcd.yaml /root/etcd.yaml.bak
sudo vi /etc/kubernetes/manifests/etcd.yaml
```
Find the `volumes:` entry named `etcd-data` and change its `hostPath.path` from
`/var/lib/etcd` to `/var/lib/etcd-restore`. Leave the `volumeMounts` alone.

The kubelet restarts etcd, and the API server reconnects. This can take a minute or two;
`kubectl` errors in the meantime are normal. Watch with:
```bash
watch -n2 'sudo crictl ps --name "etcd|kube-apiserver"'
```
**What it does:** every 2 seconds, lists running containers whose name matches `etcd` or
`kube-apiserver` (`--name` takes a regex). You'll see them disappear and come back with new
IDs.

**Check:** `kubectl get ns oops` returns `NotFound`.

## Before you move on
1. Why restore into a *new* data directory instead of over `/var/lib/etcd`?
2. You changed the `hostPath`, not the `--data-dir` flag. Why does that work? What would
   you have to change if you'd edited `--data-dir` instead?
3. Anything created between the snapshot and the restore is gone. In a real cluster, what
   else would be out of sync after a restore? Think about the nodes and running pods.

**Exam mode:** restore your VM snapshot and redo workbook A8 using only the
*"Operating etcd clusters for Kubernetes"* page.
