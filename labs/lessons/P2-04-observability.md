# P2-4: A team app with metrics, a dashboard and an alert

> Roadmap: Phase 2, "Grafana: build one dashboard for a sample app; fire one alert on purpose" · Needs: P2-3

**In this section you will learn** how an app goes from "running" to "observed". You'll
deploy a sample app for team-a through Argo CD, have Prometheus scrape it (and find out why
it can't at first), build a Grafana dashboard and save it in git, and write an alert that
you then trigger on purpose.

The app is **podinfo**, a small Go web app made for demos like this. It exposes Prometheus
metrics, health endpoints, and `/status/<code>` for returning any HTTP status you ask for.

## Step 1: A place for team apps
Create `gitops/apps/team-a.yaml`. It's a new Application that watches team-a's folder:
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: team-a
  namespace: argocd
  annotations:
    argocd.argoproj.io/sync-wave: "2"   # after platform creates the namespace
spec:
  project: default
  source:
    repoURL: git@github.com:kasher9/k8s-homelab.git
    targetRevision: main
    path: gitops/teams/team-a
  destination:
    server: https://kubernetes.default.svc
    namespace: team-a
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [SkipDryRunOnMissingResource=true]
```
**What it does:**
- `sync-wave` orders syncs: when the root app syncs, it applies resources in lower waves
  before higher ones.
- `source` is where to read from: this repo, branch `main`, folder `gitops/teams/team-a`.
- `destination` is where to apply it. `https://kubernetes.default.svc` means "the cluster
  Argo CD itself runs in", and `namespace` is the default for any resource without one.
- `automated` turns on auto-sync with pruning and self-heal (P2-2).
- `SkipDryRunOnMissingResource=true` lets the sync go ahead even if a resource's type (CRD)
  isn't installed yet when Argo CD does its dry run, which matters for the ServiceMonitor
  below.

## Step 2: The app
Create `gitops/teams/team-a/podinfo.yaml`:
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: podinfo
spec:
  replicas: 2
  selector: { matchLabels: { app: podinfo } }
  template:
    metadata: { labels: { app: podinfo } }
    spec:
      containers:
      - name: podinfo
        image: ghcr.io/stefanprodan/podinfo:6.17.0
        ports: [{ name: http, containerPort: 9898 }]
        readinessProbe: { httpGet: { path: /readyz, port: http } }
        livenessProbe:  { httpGet: { path: /healthz, port: http } }
        resources:
          requests: { cpu: 50m, memory: 64Mi }
          limits:   { memory: 128Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: podinfo
  labels: { app: podinfo }
spec:
  selector: { app: podinfo }
  ports: [{ name: http, port: 9898, targetPort: http }]
```
**What it does:**
- The container port is *named* `http`, and the probes and the Service's `targetPort` refer
  to it by name, so the number only lives in one place.
- The Service carries the label `app: podinfo` on *itself* (under `metadata`), separately
  from the `selector` that picks pods. You'll see why in Step 3.

And `gitops/teams/team-a/kustomization.yaml`:
```yaml
resources:
  - podinfo.yaml
```
Commit, push, then `argocd app get root --refresh`. (Refresh `root`, not `team-a`: the
`team-a` Application doesn't exist until root sees the new file in `gitops/apps/`.)

**Check:** `kubectl -n team-a get pods` shows two podinfo pods `Running`.

Look at what it exposes:
```bash
kubectl -n team-a port-forward svc/podinfo 9898 &
curl -s localhost:9898 | head -5
curl -s localhost:9898/metrics | grep -E '^http_request' | head
kill %1
```
**What it does:**
- `port-forward svc/podinfo 9898` forwards local port 9898 to the Service's port 9898
  (one number means the same on both sides). The trailing `&` runs it in the background
  so you keep your prompt.
- The first `curl` fetches the home page (podinfo returns JSON about itself).
- `/metrics` is the Prometheus endpoint. `grep -E '^http_request'` keeps lines *starting*
  with `http_request` (`^` = start of line), skipping the `# HELP` and `# TYPE` comments.
- `kill %1` stops background job number 1 in this shell, i.e. the port-forward.
  (`jobs` lists them.)

Note the exact name of the request counter and which label holds the HTTP status code.
You'll need both below.

## Step 3: Ask Prometheus to scrape it
A **ServiceMonitor** tells the Prometheus Operator which Services to scrape. Add it to
`podinfo.yaml`:
```yaml
---
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: podinfo
spec:
  selector: { matchLabels: { app: podinfo } }
  endpoints: [{ port: http, interval: 15s }]
```
**What it does:** `selector` matches *Services* by their labels (that's the label you put on
the Service's metadata). `endpoints` says to scrape the Service port named `http` every 15
seconds, on the default path `/metrics`. Prometheus then scrapes each pod behind the
Service directly.

Push, then open Prometheus:
```bash
kubectl -n monitoring get svc | grep prometheus
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090 &
```
**What it does:** the first line finds the Prometheus Service's name; the second forwards
its port 9090 to your machine in the background, as above.

Go to http://localhost:9090/targets and find `team-a/podinfo`.

**Check:** the targets show up, but they're **DOWN** with a timeout. Before reading on,
work out why. Hint: look at what's in `gitops/platform/namespaces/team-a.yaml`.

## Step 4: Fix it the right way
team-a denies all ingress except from its own namespace, so Prometheus (in `monitoring`)
gets dropped. The fix is a narrow exception owned by the app. Create
`gitops/teams/team-a/allow-prometheus.yaml`:
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-prometheus-scrape
spec:
  podSelector: { matchLabels: { app: podinfo } }
  policyTypes: [Ingress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: { kubernetes.io/metadata.name: monitoring }
    ports: [{ port: 9898 }]
```
**What it does:** allows traffic into the podinfo pods from any pod in the `monitoring`
namespace, on port 9898 only. It adds to the existing deny-all, as in C3.

Add it to the kustomization, then push.

**Check:** both targets go **UP** within a minute.

## Step 5: Grafana and a dashboard
Add a route so Grafana is reachable. Create `gitops/platform/routes/grafana.yaml` (in
`monitoring`, backend `kube-prometheus-stack-grafana` port 80, host `grafana.homelab.lab`),
using your Argo CD route as the pattern. Add it to the platform kustomization and push.

Open https://grafana.homelab.lab (user `admin`, password `homelab`) from WSL, or port-forward
the Grafana service if your browser can't reach it.

Generate some traffic, including some errors:
```bash
kubectl -n team-a run traffic --image=busybox:1.37 -- sh -c \
  'while true; do wget -qO- http://podinfo:9898 >/dev/null; wget -qO- http://podinfo:9898/status/500 2>/dev/null; sleep 0.5; done'
```
**What it does:** starts a pod in `team-a` (so the namespace's NetworkPolicy lets it in) that
loops forever: one normal request, one request to `/status/500` (which podinfo answers with
a 500 error), then a half-second pause. `2>/dev/null` hides wget's error message for the
500. It's not `--rm`, so it keeps running until you delete it.

In Grafana, create a dashboard with a panel showing **requests per second by status code**
for team-a. Start from this query and swap in the names you found in step 2:
```
sum by (status) (rate(http_requests_total{namespace="team-a"}[1m]))
```
**What it does:** this is PromQL. `http_requests_total{namespace="team-a"}` selects the counter
series for team-a; `[1m]` takes the last minute of samples; `rate(...)` turns them into a
per-second value for each series; `sum by (status)` adds the series together, keeping one
line per status code (so the two pods are combined).

Add a second panel of your choice, for example p95 latency from the duration histogram.

## Step 6: Save the dashboard in git
Dashboards made by clicking get lost when Grafana is rebuilt. In Grafana, export the
dashboard as JSON (Share → Export, with "Export for sharing externally" off). Save it as
`gitops/teams/team-a/dashboard.json`, then add a generator to team-a's kustomization:
```yaml
configMapGenerator:
  - name: podinfo-dashboard
    namespace: monitoring
    files: [dashboard.json]
    options:
      disableNameSuffixHash: true
      labels: { grafana_dashboard: "1" }
```
**What it does:** a `configMapGenerator` makes Kustomize build a ConfigMap from files, here
with one key `dashboard.json` holding the file's contents. It's put in `monitoring`, where
Grafana runs. Normally Kustomize adds a hash of the contents to the name (so pods restart when
it changes); `disableNameSuffixHash` keeps the name fixed. `labels` adds the label Grafana
looks for.

Grafana's sidecar loads any ConfigMap with that label. Delete the dashboard in the Grafana
UI, push, and **check** it comes back.

## Step 7: An alert you trigger on purpose
Create `gitops/teams/team-a/alerts.yaml`:
```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: podinfo
  labels:
    release: kube-prometheus-stack
spec:
  groups:
  - name: podinfo
    rules:
    - alert: PodinfoHighErrorRate
      expr: sum(rate(http_requests_total{namespace="team-a",status=~"5.."}[2m])) > 0.5
      for: 1m
      labels: { severity: warning }
      annotations:
        summary: "podinfo is returning {{ $value | humanize }} errors/s"
```
**What it does:**
- A PrometheusRule is the Operator's way of handing alerting rules to Prometheus. Rules
  sit in named `groups` that are evaluated together.
- `expr` is the condition. `status=~"5.."` is a regex match: any status starting with `5`
  followed by two characters. The alert is active while total 5xx errors/s is above 0.5.
- `for: 1m` is how long `expr` must stay true before the alert moves from `Pending` to
  `Firing`.
- `labels` are attached to the alert; `annotations` are human-readable text. `{{ $value | humanize }}` inserts the current value, formatted.

Fix the metric and label names if yours differ, add the file to the kustomization and push.

The `traffic` pod sends about 2 errors per second, so the alert should fire. Check
http://localhost:9090/alerts: it goes `Pending`, then `Firing` after a minute.

Now delete the `traffic` pod and watch the alert resolve.

## Before you move on
1. Why does the PrometheusRule need the `release: kube-prometheus-stack` label, when the
   ServiceMonitor didn't need any label? Look at the `*SelectorNilUsesHelmValues` settings in
   `gitops/apps/kube-prometheus-stack.yaml`.
2. Why does the alert use `rate(...)` instead of the raw counter? What does `for: 1m` protect against?
3. The NetworkPolicy fix lives in team-a's folder, not in `gitops/platform/`. Argue for and
   against that choice.
4. Your alert fires, but nobody is told. What's missing, and where would you configure it?
