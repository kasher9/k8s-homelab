# Part C: Services & Networking (20%)

> Workbook tasks C1–C5 · Run on: `cp1` (curl tests from WSL) · Needs: B1's `web` Deployment and Service

---

## C1: Service types and endpoints
> Curriculum SN-3

**In this section you will learn** how each Service type builds on the one before
(ClusterIP, then NodePort, then LoadBalancer), how Services find their pods through
EndpointSlices, and why a LoadBalancer stays `<pending>` on your own VMs.

### Step 1: ClusterIP, reachable only inside the cluster
```bash
kubectl get svc web
kubectl get endpointslices -l kubernetes.io/service-name=web -o wide
kubectl run curl --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- http://web | head -4
```
**What it does:**
- `get svc web` shows the Service's type and its `CLUSTER-IP`, a virtual IP from your
  Service CIDR.
- `get endpointslices -l kubernetes.io/service-name=web` shows the pod IPs behind it (see B4
  for this label).
- `kubectl run ... --rm -it --restart=Never -- <cmd>` is the throwaway-pod pattern: `-it`
  attaches your terminal to it, `--restart=Never` makes it a plain pod, and `--rm` deletes it
  when the command exits. Here it fetches `http://web` from inside the cluster, which is
  the only place a ClusterIP is reachable from. `head -4` trims the HTML.

Compare the EndpointSlice IPs with `kubectl get pods -l app=web -o wide`.

### Step 2: NodePort, a port on every node
```bash
kubectl expose deployment web --name=web-np --type=NodePort --port=80
kubectl get svc web-np
```
**What it does:** creates a second Service for the same pods, named `web-np`, of type
`NodePort`. Kubernetes picks a port from 30000–32767 and opens it on every node. `--port=80`
is the Service's own port; `get svc` shows both as `80:3xxxx`.

From your **WSL shell**, using the port in the `80:3xxxx` column:
```bash
curl -sI http://<w1-ip>:<nodeport> | head -1
curl -sI http://<cp1-ip>:<nodeport> | head -1
```
**What it does:** requests just the headers (`-I`) from each node's IP on the NodePort, from
outside the cluster. `head -1` keeps the status line.

**Check:** both return `200 OK`, even via `cp1`, which isn't running any web pods.

### Step 3: LoadBalancer
```bash
kubectl expose deployment web --name=web-lb --type=LoadBalancer --port=80
kubectl get svc web-lb
```
**What it does:** creates a third Service, of type `LoadBalancer`, which asks for an external
IP to be assigned to it.

**Check:** `EXTERNAL-IP` stays `<pending>`, but it still has a ClusterIP and a NodePort.

**Answer before moving on:** Why does it stay pending here but work on EKS? Name one project
that fixes this on bare VMs, and say what it would need from your `10.97.0.0/24` network.
Why did the NodePort answer on `cp1`?

---

## C2: CoreDNS
> Curriculum SN-6

**In this section you will learn** how pods find Services by name, the full DNS name format,
and how to customise CoreDNS.

### Step 1: Resolve names from a pod
```bash
kubectl run dns --image=busybox:1.37 --rm -it --restart=Never -- sh
```
**What it does:** starts a throwaway busybox pod and gives you a shell inside it. It's
deleted when you `exit`.

Inside the pod:
```sh
cat /etc/resolv.conf
nslookup web
nslookup web.default
nslookup web.default.svc.cluster.local
exit
```
**What it does:**
- `/etc/resolv.conf` is the DNS client config the kubelet wrote for this pod: which DNS
  server to ask (`nameserver`), and which suffixes to try on short names (`search`).
- `nslookup <name>` asks the DNS server to resolve a name and prints the answer. The three
  lookups go from the shortest name to the fully qualified one:
  `<service>.<namespace>.svc.<cluster-domain>`.

Note the `nameserver` IP (it's in your `172.20.0.0/16` range) and the `search` line. Then
match the nameserver to `kubectl -n kube-system get svc kube-dns`.

### Step 2: Add a custom host entry
```bash
kubectl -n kube-system edit configmap coredns
```
**What it does:** `kubectl edit` downloads the object, opens it in your editor (`vi` by
default, or whatever `$EDITOR` is), and applies your changes when you save and quit. CoreDNS's
config file (the *Corefile*) is stored in this ConfigMap.

Inside the `.:53 {` block, just above the `forward` line, add:
```
hosts {
   10.97.0.250 legacy.lab
   fallthrough
}
```
`.:53` means "all names, on port 53". The `hosts` plugin answers from a list in
`/etc/hosts` format. Plugins sit in a chain, and `forward` (which sends queries to the
node's upstream DNS) is the last link.

CoreDNS reloads its config by itself within about a minute. Then:
```bash
kubectl run dns --image=busybox:1.37 --rm -it --restart=Never -- nslookup legacy.lab
```
**Check:** it returns `10.97.0.250`. If it doesn't, check `kubectl -n kube-system logs -l k8s-app=kube-dns`
(`logs -l` prints logs from every pod with that label).

**Answer before moving on:** Why does `nslookup web` work from the `default` namespace but
not from `team-a`? What's the `fallthrough` line for?

---

## C3: Network Policies
> Curriculum SN-2

**In this section you will learn** how to deny all traffic to a namespace, then allow only
specific traffic, and the YAML indentation mistake that turns "AND" into "OR".

### Step 1: An app in team-b
```bash
kubectl create namespace team-a --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace team-b --dry-run=client -o yaml | kubectl apply -f -
kubectl create deployment api -n team-b --image=nginx:1.27
kubectl expose deployment api -n team-b --port=80
```
**What it does:**
- `create ... --dry-run=client -o yaml | kubectl apply -f -` is the idempotent way to create
  something: `create` fails if the object exists, but `apply` doesn't. You may already have
  these namespaces from A9 and B5.
- The other two lines create an nginx Deployment and a Service for it in `team-b`.

Before any policy, everything can reach it:
```bash
kubectl run t --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- -T2 http://api.team-b | head -1
```
**What it does:** a throwaway pod in `default` fetches `http://api.team-b` (Service `api` in
namespace `team-b`). `-T2` gives up after 2 seconds, so a blocked request fails fast.

### Step 2: Deny all ingress to team-b
```bash
cat <<EOF | kubectl apply -n team-b -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: default-deny-ingress }
spec:
  podSelector: {}
  policyTypes: [Ingress]
EOF
```
**What it does:**
- `podSelector: {}` (empty) selects every pod in the namespace.
- `policyTypes: [Ingress]` says this policy governs incoming traffic. It lists no `ingress:`
  rules, so nothing is allowed in. Once any policy selects a pod for a direction, only
  traffic some policy explicitly allows gets through.

Run the same `wget` test again. **Check:** it times out.

### Step 3: Allow only frontends from team-a
```bash
cat <<EOF | kubectl apply -n team-b -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: allow-team-a-frontend }
spec:
  podSelector:
    matchLabels: { app: api }
  policyTypes: [Ingress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: { kubernetes.io/metadata.name: team-a }
      podSelector:
        matchLabels: { role: frontend }
    ports:
    - { protocol: TCP, port: 80 }
EOF
```
**What it does:**
- The top `podSelector` says which pods this policy protects: the `api` pods.
- `ingress: - from:` lists the allowed sources. `namespaceSelector` matches namespaces by
  label; every namespace automatically gets a `kubernetes.io/metadata.name` label holding
  its own name. `podSelector` here matches source pods by label.
- `ports:` limits the allowed traffic to TCP port 80.
- Policies add up: traffic is allowed if *any* policy allows it, so this sits alongside the
  deny-all.

Look closely: `namespaceSelector` and `podSelector` are in the **same** list item (only one `-`).

### Step 4: Prove allowed *and* denied
```bash
# allowed: team-a + role=frontend
kubectl run fe -n team-a --labels=role=frontend --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- -T2 http://api.team-b | head -1
# denied: team-a, no label
kubectl run other -n team-a --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- -T2 http://api.team-b
# denied: right label, wrong namespace
kubectl run fe --labels=role=frontend --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- -T2 http://api.team-b
```
**What it does:** three throwaway pods try the same request, each with a different
combination of namespace (`-n`) and label (`--labels` sets labels on the pod).

**Check:** only the first returns HTML.

**Answer before moving on:** What would the policy allow if you put a `-` in front of
`podSelector` as well, making two list items? Why does the deny-all policy not break DNS for
team-b's own pods? (Hint: which direction is DNS traffic from their point of view?)

---

## C4: Ingress
> Curriculum SN-5

**In this section you will learn** how an Ingress controller routes HTTP paths to different
Services. ingress-nginx has been retired, so you'll use Traefik. The Ingress resource you
write is the same whichever controller runs it.

### Step 1: Install Traefik on a fixed NodePort
```bash
helm repo add traefik https://traefik.github.io/charts
helm install traefik traefik/traefik --version 42.4.1 -n traefik --create-namespace \
  --set service.spec.type=NodePort --set ports.web.nodePort=30080
kubectl get ingressclass
```
**What it does:**
- Installs the Traefik chart into its own namespace (see A11 for the Helm flags).
- `service.spec.type=NodePort` makes Traefik's own Service a NodePort instead of a
  LoadBalancer (which would stay pending, as in C1). `ports.web.nodePort=30080` fixes the
  HTTP port at 30080 instead of a random one, so you know where to curl.
- `get ingressclass` lists the IngressClasses; the chart creates one named `traefik`.

### Step 2: Two small apps
`http-echo` replies with whatever text you give it:
```bash
kubectl run app1 --image=hashicorp/http-echo:1.0 -- -text=app1
kubectl run app2 --image=hashicorp/http-echo:1.0 -- -text=app2
kubectl expose pod app1 --port=5678
kubectl expose pod app2 --port=5678
```
**What it does:** starts two pods. Everything after `--` is passed as arguments to the
image's program, so `-text=app1` sets its reply. `expose pod` creates a Service for each
pod on port 5678, http-echo's default port.

### Step 3: The Ingress
```bash
kubectl create ingress apps --class=traefik \
  --rule="/app1*=app1:5678" --rule="/app2*=app2:5678"
kubectl get ingress apps -o yaml | grep -A12 'rules:'
```
**What it does:**
- `create ingress` makes an Ingress resource. `--class=traefik` sets `ingressClassName`.
- Each `--rule="<path>=<service>:<port>"` adds a routing rule. (You can put a host in front,
  like `host/path=svc:port`; with no host, it matches any.)
- The second line shows the YAML that kubectl generated, from `rules:` onward (`-A12`
  prints 12 lines after the match). It's worth reading, since in the exam you'll often
  write Ingress YAML by hand.

The `*` makes the path type `Prefix` instead of `Exact`.

**Check, from WSL:**
```bash
curl http://<w1-ip>:30080/app1
curl http://<w1-ip>:30080/app2
```

**Answer before moving on:** What's the difference between the Ingress *resource* and the
Ingress *controller*? What happens to an Ingress with no `ingressClassName` if no class is
marked default?

---

## C5: Gateway API
> Curriculum SN-4

**In this section you will learn** Gateway API, the successor to Ingress. It splits
responsibilities into GatewayClass (which implementation to use), Gateway (the listener,
owned by the platform team) and HTTPRoute (the routing rules, owned by app teams). You'll
split traffic 80/20 between two apps.

### Step 1: Install Envoy Gateway
This also installs the Gateway API CRDs. Free some RAM first by removing Traefik:
```bash
helm uninstall traefik -n traefik
helm install eg oci://docker.io/envoyproxy/gateway-helm --version v1.10.0 \
  -n envoy-gateway-system --create-namespace
kubectl get crd | grep gateway.networking
```
**What it does:**
- `helm uninstall` removes the Traefik release and everything it created.
- `oci://...` installs a chart straight from a container registry, with no `helm repo add`
  needed. Many projects now publish charts this way.
- `get crd | grep gateway.networking` lists the Gateway API types that came with it.

### Step 2: GatewayClass and Gateway
```bash
cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata: { name: eg }
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata: { name: eg }
spec:
  gatewayClassName: eg
  listeners:
  - { name: http, protocol: HTTP, port: 80 }
EOF
kubectl get gateway eg
```
**What it does:**
- The GatewayClass's `controllerName` must match the ID the Envoy Gateway controller
  watches for. That's how the controller knows this class is its own.
- The Gateway uses that class and declares one listener: plain HTTP on port 80. The
  controller responds by starting an Envoy proxy for it.
- `get gateway eg` shows whether the controller has accepted it (`PROGRAMMED`).

### Step 3: An HTTPRoute with weights
```bash
cat <<EOF | kubectl apply -f -
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: split }
spec:
  parentRefs: [{ name: eg }]
  rules:
  - backendRefs:
    - { name: app1, port: 5678, weight: 80 }
    - { name: app2, port: 5678, weight: 20 }
EOF
```
**What it does:**
- `parentRefs` attaches the route to the Gateway `eg`.
- The single rule has no `matches:`, so it matches every request. `backendRefs` lists the
  Services to send it to; `weight` sets each one's share of the traffic.

### Step 4: Find the port and test
Envoy Gateway creates a LoadBalancer Service for the Gateway. Like in C1, it stays
pending but gets a NodePort:
```bash
kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=eg
```
**What it does:** finds the Service Envoy Gateway created for your Gateway, using the label
it puts on it.

From WSL:
```bash
for i in $(seq 50); do curl -s http://<w1-ip>:<nodeport>/; done | sort | uniq -c
```
**What it does:** `seq 50` prints 1 to 50, so the loop sends 50 requests. The replies are
piped into `sort`, which groups identical lines, and `uniq -c`, which counts each group.

**Check:** roughly 40 `app1` and 10 `app2`.

**Answer before moving on:** In Ingress, how would you do an 80/20 split? Which Gateway API
object would a platform team own, and which would an app team own? Why is that split useful?
