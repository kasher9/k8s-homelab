# A11: Helm, Kustomize, CRDs and operators

> Workbook task A11 · Curriculum CA-6, CA-8 · Run on: `cp1`

**In this section you will learn** the two ways the exam expects you to install and customise
cluster components (Helm charts and Kustomize overlays), and how operators extend the API
with Custom Resource Definitions (CRDs). You'll install metrics-server with Helm and roll
it back, build a Kustomize base with a prod overlay, then install cert-manager and create
one of its custom resources.

## Part 1: Helm

### Step 1: Install a chart with a value overridden
On kubeadm, kubelets serve metrics using self-signed certificates, so metrics-server needs
a flag to accept them:
```bash
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server
helm install metrics-server metrics-server/metrics-server -n kube-system \
  --set 'args={--kubelet-insecure-tls}'
```
**What it does:**
- `helm repo add` registers the chart repository under the name `metrics-server`.
- `helm install <release> <repo>/<chart> -n <namespace>` installs the chart as a release
  named `metrics-server`.
- `--set 'args={...}'` sets the chart value `args`. Curly braces are Helm's syntax for a
  list, so this makes `args` a one-item list containing the flag. The single quotes stop your
  shell from interpreting the braces.

**Check:** after about 30s, `kubectl top nodes` shows CPU and memory. (`top` reads from the
metrics API that metrics-server provides; without it, it errors.)

### Step 2: Upgrade, inspect, roll back
```bash
helm upgrade metrics-server metrics-server/metrics-server -n kube-system --reuse-values --set replicas=2
helm history metrics-server -n kube-system
helm get values metrics-server -n kube-system
helm rollback metrics-server 1 -n kube-system
helm history metrics-server -n kube-system
```
**What it does:**
- `helm upgrade` re-renders the chart with new values and applies the differences.
  `--reuse-values` keeps the values from the last release (your `args`) and adds
  `replicas=2` on top. Without it, values you don't repeat go back to the chart defaults.
- `helm history` lists every revision of the release, with its status.
- `helm get values` shows the values you supplied for the current revision (not the
  chart's defaults).
- `helm rollback <release> <revision>` re-applies revision 1's configuration.

**Check:** `kubectl -n kube-system get deploy metrics-server` is back to 1 replica, and the
history shows three revisions. A rollback adds a new revision instead of deleting the old
ones.

### Step 3: Render without installing
```bash
helm template metrics-server metrics-server/metrics-server --set replicas=3 | less
```
**What it does:** renders the chart's templates with your values and prints the resulting
Kubernetes YAML, without contacting the cluster. `| less` lets you scroll through it
(`q` to quit, `/` to search).

## Part 2: Kustomize

### Step 4: A base
```bash
mkdir -p ~/kz/base ~/kz/overlays/prod && cd ~/kz
kubectl create deployment shop --image=nginx:1.26 --dry-run=client -o yaml > base/deployment.yaml
cat > base/kustomization.yaml <<EOF
resources:
  - deployment.yaml
EOF
```
**What it does:**
- `mkdir -p` creates both directories (and their parents) in one go.
- The `--dry-run=client -o yaml` line generates a Deployment manifest without creating it
  (see A7) and saves it in `base/`.
- `cat > file <<EOF ... EOF` writes the heredoc into a file. A `kustomization.yaml` is what
  makes a directory a Kustomize directory; `resources:` lists the manifests it includes.

### Step 5: A prod overlay
An overlay points at the base and only describes what's different:
```bash
cat > overlays/prod/kustomization.yaml <<EOF
resources:
  - ../../base
namespace: default
replicas:
  - name: shop
    count: 3
labels:
  - pairs:
      env: prod
images:
  - name: nginx
    newTag: "1.27"
EOF
kubectl kustomize overlays/prod
```
**What it does:**
- `resources: - ../../base` pulls in everything the base produces.
- `namespace:` sets the namespace on every resource.
- `replicas:` overrides the replica count of the Deployment named `shop`.
- `labels: - pairs:` adds `env: prod` to every resource's labels.
- `images:` rewrites any container using image `nginx` to the tag `1.27`. The quotes keep
  YAML from reading `1.27` as a number.
- `kubectl kustomize <dir>` builds the overlay and prints the final YAML without applying it.

Read the output before applying. Check the replicas, the label and the image tag.
```bash
kubectl apply -k overlays/prod
```
**What it does:** `-k` tells `apply` the argument is a Kustomize directory. It builds the
overlay, as above, and applies the result.

**Check:** `kubectl get deploy shop -o wide --show-labels` shows 3 replicas, `nginx:1.27` and
`env=prod`. (`--show-labels` adds a column with each object's labels.)

## Part 3: CRDs and an operator

### Step 6: Install cert-manager
An operator is a controller that watches its own custom resource types. cert-manager adds
types like `Issuer` and `Certificate`, and creates TLS secrets from them:
```bash
helm repo add jetstack https://charts.jetstack.io
helm install cert-manager jetstack/cert-manager --version v1.21.3 \
  -n cert-manager --create-namespace --set crds.enabled=true
kubectl get crd | grep cert-manager
kubectl explain certificate.spec | head -30
```
**What it does:**
- `--create-namespace` creates the `cert-manager` namespace if it doesn't exist.
- `--set crds.enabled=true` tells the chart to install cert-manager's CRDs too (it doesn't
  by default).
- `get crd | grep cert-manager` lists the custom resource types it added.
- `kubectl explain <type>.<field>` prints the documentation for a resource's fields, read
  from the API server. It works for CRDs as well as built-in types, which makes it very
  useful in the exam.

### Step 7: Create custom resources
```bash
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: Issuer
metadata:
  name: selfsigned
spec:
  selfSigned: {}
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: demo
spec:
  secretName: demo-tls
  dnsNames: [demo.lab]
  issuerRef:
    name: selfsigned
EOF
```
**What it does:** applies two objects from one heredoc (`---` separates YAML documents).
The `Issuer` says how certificates are signed (here, each one signs itself). The
`Certificate` asks for a cert for `demo.lab` from that issuer, stored in a Secret named
`demo-tls`.

**Check:** `kubectl get certificate demo` shows `READY True`, and `kubectl get secret demo-tls`
exists. The operator created it for you.

## Before you move on
1. What does `helm template` give you that `helm install` doesn't? When is that useful?
2. Where does Helm store release state? (Look at `kubectl -n kube-system get secrets`.)
3. In Kustomize, why put `replicas` in the overlay instead of editing the base?
4. What's the difference between a CRD and an operator? Could you have one without the other?

**Exam mode:** using only helm.sh/docs and kubernetes.io, install `kyverno` with Helm into its
own namespace with one value overridden, then roll back a change to it.
