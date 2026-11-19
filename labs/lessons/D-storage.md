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
**Check:** the policy is `Retain`, and the PV is now `Released`, not `Available`.

### Step 2: Try to re-claim it
Re-create the same PVC from D1 step 2, then run `kubectl get pvc data`. It stays `Pending`.
See why:
```bash
kubectl get pv pv1 -o jsonpath='{.spec.claimRef}'; echo
```

### Step 3: Free it up
```bash
kubectl patch pv pv1 --type=json -p='[{"op":"remove","path":"/spec/claimRef"}]'
kubectl get pv,pvc
```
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
**Check:** `Pending`, with an event saying it's waiting for a consumer.

### Step 3: Add a consumer
```bash
kubectl run consumer --image=busybox:1.37 --overrides='{"spec":{"volumes":[{"name":"d","persistentVolumeClaim":{"claimName":"auto"}}],"containers":[{"name":"c","image":"busybox:1.37","command":["sleep","3600"],"volumeMounts":[{"name":"d","mountPath":"/data"}]}]}}'
kubectl get pvc auto
kubectl get pv
kubectl get pod consumer -o wide
```
**Check:** the PVC is `Bound` to a PV you didn't create, on the same node as the pod.

**Answer before moving on:** What does `WaitForFirstConsumer` prevent, compared to
`Immediate`? The new PV's reclaim policy is `Delete`. What happens to it, and to the data,
when you delete the PVC?
