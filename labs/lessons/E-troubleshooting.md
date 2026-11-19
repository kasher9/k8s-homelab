# Part E: Troubleshooting (30%)

> Workbook tasks E1–E3 · The biggest exam domain

Troubleshooting can't really be scripted step by step; the skill is in choosing where to
look. So these lessons teach a **method** and the **tools**, and then you practise on
breakages you didn't cause.

---

## E1: A method, then the break-fix drills
> Curriculum TS-1 to TS-5

**In this section you will learn** a top-down routine that finds most failures within a few
commands, and then you'll practise it against broken clusters until it's automatic.

### The routine
Work down the layers. Stop at the first one that looks wrong:

| Layer | Command | You're looking for |
|---|---|---|
| 1. Nodes | `kubectl get nodes` | `NotReady`, `SchedulingDisabled` |
| 2. Control plane | `kubectl -n kube-system get pods` | anything not `Running` |
| 3. The workload | `kubectl get pods -o wide` | `Pending`, `CrashLoopBackOff`, `ImagePullBackOff`, `0/1` |
| 4. Why | `kubectl describe pod <p>` | the **Events** section at the bottom |
| 5. Inside | `kubectl logs <p> [--previous]` | the app's own error |
| 6. Traffic | `kubectl get endpointslices`, `kubectl get netpol -A` | empty endpoints, a policy in the way |
| 7. The node | `ssh` + `systemctl status kubelet`, `journalctl -u kubelet`, `crictl ps -a` | when the API itself is down |

When `kubectl` itself fails ("connection refused"), skip to layer 7 on `cp1`.

### Drills on a kind cluster (drills 1–6)
`break.sh` breaks whatever cluster your current context points to:
```bash
kubectl config use-context kind-lab
./labs/break-fix/break.sh 1
```
Fix it using the routine, without reading `break.sh`. Then `./labs/break-fix/break.sh reset`.

### Drills on the kubeadm cluster (drills 7–11)
These break the node itself, so someone else has to do it. Ask Claude to *"break the kubeadm
cluster with one of drills 7–11, without telling me which"*. Snapshot your VMs first.

**Goal:** every drill in under 10 minutes. Write up anything that took more than 15 in
`docs/incidents/` using the template.

---

## E2: Resource usage
> Curriculum TS-3

**In this section you will learn** how to find which node or pod is using the most CPU or
memory, and how that compares with what pods *requested*.

### Step 1: Live usage (needs metrics-server from A11)
```bash
kubectl top nodes
kubectl top pods -A --sort-by=memory | head -6
kubectl top pods -A --sort-by=cpu | head -6
kubectl top pod <pod> --containers
```

### Step 2: Usage vs requests
```bash
kubectl describe node w1 | sed -n '/Allocated resources/,/Events/p'
```
**Check:** compare the requested CPU % here with the live % from `kubectl top nodes`.

**Answer before moving on:** A node shows 30% CPU in `top` but new pods are `Pending` with
`Insufficient cpu`. How can both be true? Exam-style: write the name of the
heaviest-memory pod in `kube-system` to `/tmp/heavy.txt` in one command.

---

## E3: Logs and output streams
> Curriculum TS-4

**In this section you will learn** where to find logs for a crashed container, for one
container in a multi-container pod, and for the kubelet and control plane when `kubectl`
doesn't work.

### Step 1: A crashed container's previous run
```bash
kubectl run crashy --image=busybox:1.37 -- sh -c 'echo starting; sleep 5; echo "fatal: config missing"; exit 1'
sleep 20; kubectl get pod crashy
kubectl logs crashy
kubectl logs crashy --previous
```
**Check:** `--previous` shows `fatal: config missing` from the run that died.

### Step 2: Multi-container pods
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: { name: duo }
spec:
  containers:
  - { name: web, image: nginx:1.27 }
  - { name: sidecar, image: busybox:1.37, command: ["sh","-c","while true; do echo tick; sleep 5; done"] }
EOF
kubectl logs duo
kubectl logs duo -c sidecar --tail=3
kubectl logs duo --all-containers --prefix
```

### Step 3: Logs below Kubernetes (on cp1)
```bash
sudo journalctl -u kubelet --since "10 min ago" --no-pager | tail -20
sudo crictl ps -a --name kube-apiserver
sudo crictl logs --tail 20 <container-id>
ls /var/log/pods/ | head
```
**Check:** you can explain which of these still work if the API server is down, and which
work if the kubelet is down too.

**Answer before moving on:** `kubectl logs` returns nothing, but the app is definitely
running. Name two reasons this could happen. Where does a container's stdout physically end
up on the node?
