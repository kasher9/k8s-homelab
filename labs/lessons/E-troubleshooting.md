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

**What the commands do:**
- **Layer 4:** `describe pod` prints the pod's spec and status plus its recent *Events*:
  what the scheduler, kubelet and controllers did with it (scheduled, pulled image, failed
  probe, couldn't schedule because...). Events expire after about an hour.
- **Layer 5:** `logs` prints the container's stdout/stderr. `--previous` shows the output of
  the *last* run of the container, for when it has crashed and restarted.
- **Layer 6:** empty EndpointSlices mean a Service's selector matches no Ready pods.
  `get netpol -A` lists NetworkPolicies in all namespaces (`-A` = `--all-namespaces`).
- **Layer 7:** `systemctl status kubelet` shows whether the service is running, plus its
  last few log lines. `journalctl -u kubelet` shows the kubelet's full log (`-u` = unit);
  add `-f` to follow it live. `crictl ps -a` lists containers *including exited ones*, which
  is how you find a control plane component that keeps crashing.

When `kubectl` itself fails ("connection refused"), skip to layer 7 on `cp1`.

### Drills on a kind cluster (drills 1–6)
`break.sh` breaks whatever cluster your current context points to:
```bash
kubectl config use-context kind-lab
./labs/break-fix/break.sh 1
```
**What it does:** `use-context` points kubectl at the kind cluster, so that's the one the
script breaks. `break.sh 1` applies drill number 1. Run it from the repo root, since the path
is relative.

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
**What it does:**
- `top nodes` shows each node's current CPU and memory use, in absolute units and as a
  percentage of what the node can allocate.
- `top pods -A --sort-by=memory` lists pods in all namespaces, heaviest first. `head -6` is
  the header line plus the top 5.
- `--containers` breaks one pod's usage down per container.
- These numbers are short averages that metrics-server collects from the kubelets every
  few seconds, not exact real-time figures.

### Step 2: Usage vs requests
```bash
kubectl describe node w1 | sed -n '/Allocated resources/,/Events/p'
```
**What it does:** prints the `Allocated resources` section of the node report (see A3 for the
`sed` range trick). It shows the *sum of requests and limits* of all pods on the node,
as a share of the node's allocatable capacity.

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
**What it does:**
- The pod prints two lines and exits with status 1 (failure). `kubectl run` creates pods
  with `restartPolicy: Always`, so the kubelet keeps restarting it, waiting longer each
  time (*CrashLoopBackOff*).
- `sleep 20` (in your shell) gives it time to crash at least once.
- `logs crashy` shows the *current* run, which may have only just started.
  `logs --previous` shows the run before it, which got all the way to the error.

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
**What it does:**
- The pod has two containers: nginx, and a busybox loop that prints `tick` every 5 seconds.
- `logs duo` with no `-c` uses the pod's default container (the first one, unless the pod
  has a `kubectl.kubernetes.io/default-container` annotation), and tells you so.
- `-c sidecar` picks a container by name; `--tail=3` shows only the last 3 lines.
- `--all-containers` shows every container's logs; `--prefix` labels each line with the
  pod and container it came from.

### Step 3: Logs below Kubernetes (on cp1)
```bash
sudo journalctl -u kubelet --since "10 min ago" --no-pager | tail -20
sudo crictl ps -a --name kube-apiserver
sudo crictl logs --tail 20 <container-id>
ls /var/log/pods/ | head
```
**What it does:**
- `journalctl -u kubelet --since "10 min ago"` shows the kubelet's log for the last 10
  minutes. `--no-pager` prints straight out instead of opening `less`, so it can be piped.
- `crictl ps -a --name kube-apiserver` lists API server containers, including exited ones;
  copy a container ID from it.
- `crictl logs --tail 20 <id>` shows that container's last 20 log lines.
- `ls /var/log/pods/ | head` lists the first few entries in that directory.

**Check:** you can explain which of these still work if the API server is down, and which
work if the kubelet is down too.

**Answer before moving on:** `kubectl logs` returns nothing, but the app is definitely
running. Name two reasons this could happen. Where does a container's stdout physically end
up on the node?
