# Part B: Workloads & Scheduling (15%)

> Workbook tasks B1–B6 · Run on: `cp1` · Needs: a working cluster (A4), and metrics-server (A11) for B3

You already know most of this from the CKAD. These lessons focus on what the CKA adds:
rollout control, autoscaling, probes affecting traffic, and how the scheduler decides
where pods go.

---

## B1: Rolling updates and rollbacks
> Curriculum WS-1

**In this section you will learn** how a Deployment replaces pods during an update, how to
limit how many go down at once, and how to roll back to an earlier revision.

### Step 1: Create the Deployment and limit unavailability
```bash
kubectl create deployment web --image=nginx:1.26 --replicas=4
kubectl patch deployment web -p '{"spec":{"strategy":{"rollingUpdate":{"maxUnavailable":1,"maxSurge":1}}}}'
```
**What it does:**
- `create deployment` makes `web` with 4 nginx 1.26 pods.
- `kubectl patch -p '<json>'` changes just the fields in the JSON and leaves the rest of the
  object alone. It's handy for one-field changes without opening an editor. The nesting
  mirrors the YAML path `spec.strategy.rollingUpdate`.

`maxUnavailable: 1` means at most one pod below the desired 4 during an update.
`maxSurge: 1` means at most one extra pod above 4.

### Step 2: Update and record why
```bash
kubectl set image deployment/web nginx=nginx:1.27
kubectl annotate deployment web kubernetes.io/change-cause="bump nginx to 1.27"
kubectl rollout status deployment/web
kubectl rollout history deployment/web
```
**What it does:**
- `set image deployment/web nginx=nginx:1.27` changes the image of the container named
  `nginx` (the name `create deployment` gave it). Changing the pod template is what triggers
  a rollout.
- `annotate ... kubernetes.io/change-cause=...` attaches a note to the Deployment. The
  `rollout history` command shows this annotation in its `CHANGE-CAUSE` column.
- `rollout status` waits and reports progress until the rollout finishes.
- `rollout history` lists the Deployment's revisions.

### Step 3: Roll back to revision 1
```bash
kubectl rollout history deployment/web --revision=1
kubectl rollout undo deployment/web --to-revision=1
kubectl get deploy web -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```
**What it does:**
- `rollout history --revision=1` shows the pod template saved for revision 1, so you can
  confirm it's the one you want before rolling back.
- `rollout undo --to-revision=1` rolls back to that template. Without `--to-revision` it
  goes back one revision.
- The `jsonpath` line prints just the current image (see A8 for `jsonpath` and `; echo`).

**Check:** the image is `nginx:1.26` again, and `rollout history` now shows revision 3. The
old revision 1 is gone from the list.

**Answer before moving on:** During the update, run `kubectl get rs` in a second terminal.
What do the two ReplicaSets do, and what is a rollback doing to them?

---

## B2: ConfigMaps and Secrets
> Curriculum WS-2

**In this section you will learn** the two ways to feed config into a pod (environment
variables and mounted files) and the important difference between them when the config
changes.

### Step 1: Create the config
```bash
kubectl create configmap app-config --from-literal=COLOR=blue --from-literal=MODE=dev
kubectl create secret generic app-secret --from-literal=PASSWORD=s3cret
```
**What it does:**
- `create configmap` makes a ConfigMap with two keys. Each `--from-literal=KEY=value` adds
  one key. (`--from-file` would use a file's contents instead.)
- `create secret generic` makes a Secret the same way. `generic` is the plain key/value
  type, as opposed to `tls` or `docker-registry`. kubectl base64-encodes the values for you.

### Step 2: A pod that uses both ways
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: config-demo
spec:
  containers:
  - name: app
    image: busybox:1.37
    command: ["sh", "-c", "sleep 3600"]
    envFrom:
    - configMapRef: { name: app-config }
    env:
    - name: PASSWORD
      valueFrom:
        secretKeyRef: { name: app-secret, key: PASSWORD }
    volumeMounts:
    - { name: cfg, mountPath: /etc/config }
  volumes:
  - name: cfg
    configMap: { name: app-config }
EOF
kubectl exec config-demo -- sh -c 'echo $COLOR $PASSWORD; cat /etc/config/COLOR'
```
**What it does:**
- `envFrom: configMapRef` turns *every* key in the ConfigMap into an environment variable.
- `env: valueFrom: secretKeyRef` sets one variable from one key of the Secret.
- The `volumes:` entry makes a volume from the ConfigMap; `volumeMounts:` mounts it at
  `/etc/config`, where each key appears as a file whose contents are the value.
- `{ name: cfg, ... }` is YAML's inline (flow) style for a map, the same as writing the
  keys on separate lines.
- In the `exec` line, `sh -c '...'` runs the whole string in a shell *inside the pod*. The
  single quotes stop your own shell expanding `$COLOR` first, where it isn't set.

### Step 3: Change the ConfigMap
```bash
kubectl patch configmap app-config -p '{"data":{"COLOR":"green"}}'
```
**What it does:** changes the `COLOR` key in the ConfigMap's `data` to `green`. The pod
isn't touched.

Check both every 15 seconds for about a minute:
```bash
kubectl exec config-demo -- sh -c 'echo env=$COLOR file=$(cat /etc/config/COLOR)'
```
**Check:** the file changes to `green`. The env var stays `blue`.

**Answer before moving on:** Why does one update and not the other? What's the usual way to
make a Deployment pick up an env var change? Bonus: the Secret is base64, not encrypted.
Where would you configure encryption at rest?

---

## B3: Horizontal Pod Autoscaler
> Curriculum WS-3

**In this section you will learn** how the HPA scales a Deployment based on CPU, and why
it needs both metrics-server and resource requests to work.

### Step 1: Give web CPU requests and a Service
The HPA measures CPU as a percentage *of the request*, so pods without a request can't be
autoscaled on CPU:
```bash
kubectl set resources deployment web --requests=cpu=50m
kubectl expose deployment web --port=80
```
**What it does:**
- `set resources --requests=cpu=50m` sets a CPU request on the Deployment's container (and
  triggers a rollout). `50m` is 50 millicores, i.e. 5% of one CPU.
- `expose deployment web --port=80` creates a ClusterIP Service named `web` that selects
  the Deployment's pods, so the load generator below can reach them at `http://web`.

### Step 2: Create the HPA
```bash
kubectl autoscale deployment web --min=2 --max=6 --cpu=50%
kubectl get hpa web
```
**What it does:** `autoscale` creates a HorizontalPodAutoscaler that keeps `web` between 2
and 6 replicas, adding pods when average CPU use goes above 50% of the request and
removing them when it falls below.

**Check:** within a minute, `TARGETS` shows a percentage instead of `<unknown>`.

### Step 3: Generate load and watch
```bash
kubectl run load --image=busybox:1.37 --restart=Never -- sh -c 'while true; do wget -q -O- http://web >/dev/null; done'
kubectl get hpa web -w
```
**What it does:**
- `--restart=Never` creates a plain pod (rather than restarting it when it exits).
- The shell loop requests `http://web` forever. `wget -q -O-` fetches quietly and writes the
  page to stdout, which `>/dev/null` throws away; the point is just to keep nginx busy.
- `get hpa web -w` watches the HPA as `TARGETS` and `REPLICAS` change.

**Check:** replicas climb toward 6. Then `kubectl delete pod load` and watch them come back
down. That takes about 5 minutes, which is expected.

**Answer before moving on:** Why does scale-down take so much longer than scale-up? What
would `TARGETS` show if metrics-server were missing?

---

## B4: Probes
> Curriculum WS-4

**In this section you will learn** the job of each probe type: **startup** (is it done
booting?), **liveness** (should it be restarted?) and **readiness** (should it get traffic?).
You'll see a failing readiness probe take a pod out of its Service without restarting it.

### Step 1: Deploy with all three probes
```bash
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata: { name: probed }
spec:
  replicas: 2
  selector: { matchLabels: { app: probed } }
  template:
    metadata: { labels: { app: probed } }
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        startupProbe:
          httpGet: { path: /, port: 80 }
          failureThreshold: 30
          periodSeconds: 2
        livenessProbe:
          tcpSocket: { port: 80 }
        readinessProbe:
          httpGet: { path: /, port: 80 }
          periodSeconds: 3
EOF
kubectl expose deployment probed --port=80
kubectl get endpointslices -l kubernetes.io/service-name=probed
```
**What it does:**
- `selector.matchLabels` and the template's `labels` must match; that's how the Deployment
  knows which pods are its own.
- Each probe is a check the kubelet runs against the container. `httpGet` passes if
  `GET /` on port 80 returns a 2xx or 3xx status. `tcpSocket` passes if a TCP connection to
  the port opens. `periodSeconds` is how often to check, and `failureThreshold` is how many
  failures in a row count as failed. So the startup probe allows up to 30 × 2s = 60s to boot.
- `expose` creates a Service for the pods.
- An *EndpointSlice* lists the pod IPs a Service currently sends traffic to. They're linked
  to their Service by the `kubernetes.io/service-name` label, which is what `-l` filters on.

**Check:** the EndpointSlice lists two pod IPs.

### Step 2: Break readiness on one pod
Delete nginx's index page in one pod, so `/` returns 403:
```bash
POD=$(kubectl get pod -l app=probed -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- rm /usr/share/nginx/html/index.html
kubectl get pods -l app=probed -w
```
**What it does:**
- The first line stores the name of the first matching pod in the shell variable `POD`.
  `get pod` returns a list, so the path starts at `.items[0]`.
- `exec $POD -- rm ...` deletes the default page inside that pod.
- `get pods -w` watches the pods' `READY` and `RESTARTS` columns.

**Check:** that pod goes `0/1` but its `RESTARTS` stays 0, and the EndpointSlice now lists
only one IP.

**Answer before moving on:** Why didn't the pod restart? What would have happened if the
liveness probe had used `httpGet /` instead of `tcpSocket`? When do you need a startup probe?

---

## B5: Scheduling and admission
> Curriculum WS-5

**In this section you will learn** three ways to control where pods run (node affinity,
taints and tolerations) and how much they may use (LimitRange and ResourceQuota), and
what a rejected pod looks like.

### Step 1: Node affinity, which pulls a pod toward a node
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: { name: on-w1 }
spec:
  affinity:
    nodeAffinity:
      requiredDuringSchedulingIgnoredDuringExecution:
        nodeSelectorTerms:
        - matchExpressions:
          - { key: kubernetes.io/hostname, operator: In, values: [w1] }
  containers:
  - { name: app, image: nginx:1.27 }
EOF
kubectl get pod on-w1 -o wide
```
**What it does:**
- `requiredDuringScheduling...` makes this a hard rule: the scheduler will only place the
  pod on a node that matches. (The `preferred...` form is a soft preference instead.)
- `matchExpressions` tests node labels. `kubernetes.io/hostname` is a label every node gets
  automatically; `operator: In, values: [w1]` means "the label's value is one of these".
- `get pod -o wide` shows which node it landed on.

### Step 2: Taint and toleration, which keep pods away from a node
```bash
kubectl taint node w2 dedicated=gpu:NoSchedule
kubectl create deployment spread --image=nginx:1.27 --replicas=4
kubectl get pods -l app=spread -o wide
```
**What it does:**
- `kubectl taint node w2 key=value:effect` adds a taint to `w2`. The effect `NoSchedule`
  means the scheduler won't place new pods there unless they tolerate the taint. (Other
  effects: `PreferNoSchedule` is a soft version, and `NoExecute` also evicts running pods.)
- The Deployment is there to see where ordinary pods go.

All four land on `w1`. Now a pod that tolerates the taint:
```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: { name: gpu-job }
spec:
  tolerations:
  - { key: dedicated, operator: Equal, value: gpu, effect: NoSchedule }
  nodeSelector: { kubernetes.io/hostname: w2 }
  containers:
  - { name: app, image: nginx:1.27 }
EOF
kubectl get pod gpu-job -o wide
```
**What it does:**
- The toleration matches the taint exactly: same key, `operator: Equal` to the same value,
  same effect.
- `nodeSelector` is the simple form of node affinity: the node must have all of these labels.

### Step 3: Quota, and watch a pod get rejected
```bash
kubectl create namespace team-b
kubectl create quota team-b -n team-b --hard=pods=3,requests.cpu=500m,requests.memory=512Mi,limits.memory=1Gi
kubectl run nores -n team-b --image=nginx:1.27
```
**What it does:**
- `create quota` makes a ResourceQuota for the namespace. `--hard` sets the caps: at most 3
  pods, and the *sum* of all pods' CPU requests, memory requests and memory limits can't
  exceed those values. `Mi`/`Gi` are binary megabytes/gigabytes.
- `run nores` tries to create a pod with no resources set.

It's rejected. Read the error. Once a quota covers CPU and memory, every pod must declare
them. A LimitRange fills in defaults for pods that don't:
```bash
cat <<EOF | kubectl apply -n team-b -f -
apiVersion: v1
kind: LimitRange
metadata: { name: defaults }
spec:
  limits:
  - type: Container
    defaultRequest: { cpu: 100m, memory: 64Mi }
    default: { memory: 128Mi }
EOF
for i in 1 2 3 4; do kubectl run p$i -n team-b --image=nginx:1.27; done
kubectl describe quota team-b -n team-b
```
**What it does:**
- `apply -n team-b` puts the LimitRange in that namespace (the YAML doesn't say which).
- `type: Container` applies the rule to each container. `defaultRequest` is the request a
  container gets if it doesn't set one; `default` is the default *limit*.
- The `for` loop tries to create four pods, `p1` to `p4`.
- `describe quota` shows each limit with how much is used so far.

**Check:** `p1`–`p3` are created and `p4` is rejected for exceeding `pods=3`.

Clean up so later lessons aren't blocked:
```bash
kubectl taint node w2 dedicated=gpu:NoSchedule-
kubectl delete deploy spread; kubectl delete pod on-w1 gpu-job
kubectl delete quota,limitrange --all -n team-b; kubectl delete pod --all -n team-b
```
**What it does:** the trailing `-` on the taint *removes* it. `delete quota,limitrange --all`
deletes every object of both types in the namespace.

**Answer before moving on:** Why did `gpu-job` need both a toleration *and* a nodeSelector?
What does `IgnoredDuringExecution` mean? Is the quota checked when a pod is scheduled, or
when it's created?

---

## B6: Static pods
> Curriculum WS-5, CA-3

**In this section you will learn** how the kubelet runs pods without the API server, the same
mechanism the control plane uses (A5), and why you can't delete them with kubectl.

### Step 1: Find the static pod path on w1
```bash
multipass shell w1
sudo grep staticPodPath /var/lib/kubelet/config.yaml
```
**What it does:** opens a shell on `w1` and prints the line of the kubelet config that names
the directory it watches for static pod manifests.

### Step 2: Write a pod manifest there
```bash
sudo mkdir -p /etc/kubernetes/manifests
sudo tee /etc/kubernetes/manifests/static-web.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: static-web
spec:
  containers:
  - name: nginx
    image: nginx:1.27
EOF
```
**What it does:** makes sure the directory exists (a worker's is usually empty), then writes a
plain pod manifest into it as root with `tee` and a heredoc. There's no `kubectl` here: the
kubelet notices the new file and starts the pod by itself.

### Step 3: Look at it from cp1, then try to delete it
```bash
kubectl get pods -o wide | grep static-web
kubectl delete pod static-web-w1
kubectl get pods | grep static-web
```
**What it does:** back on `cp1` (`exit` first), finds the pod in the API, tries to delete it,
then looks again.

**Check:** it comes straight back. To really remove it, delete the file on `w1`.

**Answer before moving on:** Why is the pod called `static-web-w1`? What is the object you
see in `kubectl get pods` (look up *mirror pod*), and why can't kubectl delete the real one?
