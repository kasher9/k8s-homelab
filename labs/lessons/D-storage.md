# Part D: Storage (10%)

> Workbook tasks D1–D3 · Run on: `cp1`

---

## D1: PersistentVolumes and claims
> Curriculum ST-3

**In this section you will learn** the split between a **PersistentVolume** (a piece of
storage, usually created by an admin) and a **PersistentVolumeClaim** (a request for storage
by an app), how they bind, and that the data outlives the pod.

### Step 1: Create a PV backed by a directory on w1
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolume
metadata: { name: pv1 }
spec:
  capacity: { storage: 1Gi }
  accessModes: [ReadWriteOnce]
  storageClassName: manual
  hostPath: { path: /mnt/data, type: DirectoryOrCreate }
EOF
kubectl get pv pv1
```
**What it does:**
- `capacity` is how big the volume claims to be. (For hostPath nothing enforces it; it's
  only used for matching claims.)
- `accessModes: [ReadWriteOnce]` means it can be mounted read-write by one node at a time.
- `storageClassName: manual` is just a label here: no StorageClass named `manual` has to
  exist. A claim must ask for the same class name to bind to this PV.
- `hostPath` uses a directory on a node's own filesystem. `type: DirectoryOrCreate` creates
  `/mnt/data` if it isn't there yet.
- PVs aren't namespaced, so there's no `-n` on `get pv`.

**Check:** `STATUS` is `Available`.

### Step 2: Claim it
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: data }
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: manual
  resources:
    requests: { storage: 500Mi }
EOF
kubectl get pv,pvc
```
**What it does:** creates a claim (in the `default` namespace) asking for at least 500Mi,
`ReadWriteOnce`, class `manual`. The PV controller looks for an `Available` PV that
satisfies all three and binds them together. `get pv,pvc` lists both types in one table.

**Check:** both show `Bound`. Note the PVC asked for 500Mi but got the whole 1Gi.

### Step 3: Write data, delete the pod, read it back
```bash
cat <<EOF > writer.yaml
apiVersion: v1
kind: Pod
metadata: { name: writer }
spec:
  nodeSelector: { kubernetes.io/hostname: w1 }
  containers:
  - name: app
    image: busybox:1.37
    command: ["sh", "-c", "date >> /data/log; sleep 3600"]
    volumeMounts: [{ name: d, mountPath: /data }]
  volumes:
  - name: d
    persistentVolumeClaim: { claimName: data }
EOF
kubectl apply -f writer.yaml && kubectl wait --for=condition=Ready pod/writer
kubectl delete pod writer
kubectl apply -f writer.yaml && kubectl wait --for=condition=Ready pod/writer
kubectl exec writer -- cat /data/log
```
**What it does:**
- `cat <<EOF > writer.yaml` saves the manifest to a file, because you'll apply it twice.
- The pod mounts the claim at `/data`. Its command appends (`>>`) the current date to
  `/data/log`, then sleeps to stay running.
- `kubectl wait --for=condition=Ready pod/writer` blocks until the pod is Ready (or times
  out after 30s by default), so the next command doesn't run too early.
- Then the pod is deleted and created again from the same file, and you read the log.

**Check:** two timestamps, one from each pod.

**Answer before moving on:** Why did the pod need `nodeSelector: w1`? What would you see in
`/data/log` if the second pod had landed on `w2`? Why is hostPath fine for a lab but not
production?

---

## D2: Reclaim policies
> Curriculum ST-2

**In this section you will learn** what happens to a PV when its claim is deleted, and how
to reuse it.

### Step 1: Check the policy, then delete the claim
```bash
kubectl get pv pv1 -o jsonpath='{.spec.persistentVolumeReclaimPolicy}'; echo
kubectl delete pod writer
kubectl delete pvc data
kubectl get pv pv1
```
**What it does:** prints the PV's reclaim policy (what happens to it when its claim goes
away; `Retain` is the default for PVs you create by hand). Then it deletes the pod first (a
PVC that a pod is using won't finish deleting until the pod is gone), deletes the claim, and
shows the PV's new status.

**Check:** the policy is `Retain`, and the PV is now `Released`, not `Available`.

### Step 2: Try to re-claim it
Re-create the same PVC from D1 step 2, then run `kubectl get pvc data`. It stays `Pending`.
See why:
```bash
kubectl get pv pv1 -o jsonpath='{.spec.claimRef}'; echo
```
**What it does:** prints the PV's `claimRef`, the record of which claim it's bound to: its
namespace, name and, importantly, its `uid`. Compare that `uid` with the new PVC's
(`kubectl get pvc data -o jsonpath='{.metadata.uid}'`).

### Step 3: Free it up
```bash
kubectl patch pv pv1 --type=json -p='[{"op":"remove","path":"/spec/claimRef"}]'
kubectl get pv,pvc
```
**What it does:** `--type=json` switches `patch` to a *JSON Patch*: a list of operations
instead of a partial object. A partial object can only add or change fields, while JSON Patch
can also remove one. `"op":"remove","path":"/spec/claimRef"` deletes the `claimRef` field.

**Check:** the PV goes `Available`, then binds to the waiting PVC. The old data is still in
`/mnt/data` on `w1`.

**Answer before moving on:** Why does Kubernetes make you remove the `claimRef` by hand
instead of rebinding automatically? What would the `Delete` policy do here, and why does it
not really work for hostPath? Which access modes exist, and which one is new?

---

## D3: StorageClasses and dynamic provisioning
> Curriculum ST-1

**In this section you will learn** how a StorageClass lets a PVC create its own PV on demand,
how to set a default class, and what `WaitForFirstConsumer` changes.

### Step 1: Install a provisioner and make it the default
```bash
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.37/deploy/local-path-storage.yaml
kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
kubectl get storageclass
```
**What it does:**
- `apply -f <URL>` applies a manifest straight from the web. This one installs Rancher's
  local-path provisioner (a controller that creates hostPath-style PVs on request) and a
  StorageClass named `local-path` that points at it.
- The `patch` adds the annotation that marks a StorageClass as the cluster default.
  PVCs that don't name a class get the default one.

**Check:** `local-path (default)`, with `VOLUMEBINDINGMODE WaitForFirstConsumer`.

### Step 2: A claim with no PV and no class
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: auto }
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests: { storage: 200Mi }
EOF
kubectl get pvc auto
kubectl describe pvc auto | tail -3
```
**What it does:** creates a claim with no `storageClassName`, so it's given the default
(`local-path`). No PV exists for it. `describe ... | tail -3` shows the last lines, which is
where the Events are.

**Check:** `Pending`, with an event saying it's waiting for a consumer.

### Step 3: Add a consumer
```bash
kubectl run consumer --image=busybox:1.37 --overrides='{"spec":{"volumes":[{"name":"d","persistentVolumeClaim":{"claimName":"auto"}}],"containers":[{"name":"c","image":"busybox:1.37","command":["sleep","3600"],"volumeMounts":[{"name":"d","mountPath":"/data"}]}]}}'
kubectl get pvc auto
kubectl get pv
kubectl get pod consumer -o wide
```
**What it does:**
- `kubectl run` has no flag for volumes, so `--overrides` supplies the pod spec as JSON: a
  volume `d` from the claim `auto`, and a container that mounts it at `/data` and sleeps.
  Because it replaces the `containers` list, the container is defined there in full.
- The `get` commands show the claim's status, the PV that appeared for it, and the node the
  pod is on.

**Check:** the PVC is `Bound` to a PV you didn't create, on the same node as the pod.

**Answer before moving on:** What does `WaitForFirstConsumer` prevent, compared to
`Immediate`? The new PV's reclaim policy is `Delete`. What happens to it, and to the data,
when you delete the PVC?
