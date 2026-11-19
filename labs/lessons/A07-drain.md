# A7: Node maintenance

> Workbook task A7 · Curriculum CA-4, WS-4 · Run on: `cp1`

**In this section you will learn** what `cordon` and `drain` actually do, why drain refuses
to touch some pods unless you tell it to, and what happens to each kind of pod when a node
is drained. You'll put three different kinds of pods on `w2` and drain it.

## Step 1: Put three kinds of pods on w2
**A Deployment:**
```bash
kubectl create deployment web --image=nginx:1.27 --replicas=4
```

**A DaemonSet.** There's no `kubectl create daemonset`. The usual exam trick is to generate
a Deployment and change it:
```bash
kubectl create deployment logger --image=busybox:1.37 --dry-run=client -o yaml -- sleep 3600 > ds.yaml
vi ds.yaml
```
In the file: change `kind: Deployment` to `kind: DaemonSet`, and delete the `replicas`,
`strategy` and `status` lines. Then `kubectl apply -f ds.yaml`.

**A bare pod**, with no controller managing it:
```bash
kubectl run bare --image=nginx:1.27 --overrides='{"spec":{"nodeName":"w2"}}'
```
**Check:** `kubectl get pods -o wide --field-selector spec.nodeName=w2` shows at least one
of each.

## Step 2: Cordon only
```bash
kubectl cordon w2
kubectl get nodes
kubectl get pods -o wide --field-selector spec.nodeName=w2
```
`w2` is `SchedulingDisabled`, but its pods are still running. Cordon stops *new* pods from
being scheduled there. It doesn't move anything.

## Step 3: Drain, and read why it refuses
```bash
kubectl drain w2
```
It refuses. Read both error messages; each names a flag. Add only the flags it asks for:
```bash
kubectl drain w2 --ignore-daemonsets --force
```
**Check:** `kubectl get pods -o wide` shows the `web` pods moved to `w1`, the `logger` pod
still on `w2`, and `bare` gone.

## Step 4: Uncordon
```bash
kubectl uncordon w2
kubectl get pods -o wide
```
Note where the `web` pods are now.

Clean up: `kubectl delete deploy web; kubectl delete -f ds.yaml`.

## Before you move on
1. Why does drain refuse DaemonSet pods by default, and what does `--ignore-daemonsets`
   actually do with them?
2. What happened to `bare`, and why did drain make you type `--force` for it?
3. Did the `web` pods move back to `w2` after uncordon? Why or why not? What would you do
   if you wanted them spread out again?
4. When would you also need `--delete-emptydir-data`?

**Exam mode:** redo workbook A7 without notes.
