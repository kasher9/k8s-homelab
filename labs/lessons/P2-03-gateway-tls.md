# P2-3: A Gateway with TLS, and a real hostname for Argo CD

> Roadmap: Phase 2, "Expose Argo CD through a Gateway" and "cert-manager: self-signed ClusterIssuer, then a TLS cert on the Gateway" · Needs: P2-2

**In this section you will learn** how platform teams expose services: one shared Gateway
owned by the platform team, a wildcard TLS certificate issued by your own certificate
authority through cert-manager, and an HTTPRoute per app. By the end,
`https://argocd.homelab.lab` works with a trusted certificate and no port-forward.

```
curl https://argocd.homelab.lab
   │  (/etc/hosts → LoadBalancer IP from cloud-provider-kind)
   ▼
Gateway "main" (ns gateway) ── TLS with wildcard-tls (*.homelab.lab) ◀── cert-manager
   │
   ▼  HTTPRoute "argocd" (ns argocd)
argocd-server:80
```

## Step 1: Give kind LoadBalancers real IPs
In C1 you saw a LoadBalancer stay `<pending>`. On kind, `cloud-provider-kind` plays the
role a cloud provider would. It runs as a container next to the cluster:
```bash
docker run -d --name cloud-provider-kind --restart unless-stopped --network kind \
  -v /var/run/docker.sock:/var/run/docker.sock \
  registry.k8s.io/cloud-provider-kind/cloud-controller-manager:v0.12.0
```
**What it does:**
- `docker run -d` starts the container in the background (detached) and names it.
- `--restart unless-stopped` makes Docker start it again after a reboot or crash, unless
  you stopped it yourself.
- `--network kind` puts it on the same Docker network as the kind node containers, so it
  can reach them.
- `-v /var/run/docker.sock:/var/run/docker.sock` mounts Docker's control socket into the
  container. That lets it create and manage containers on your host, which is how it
  provides a load balancer for each LoadBalancer Service.

This is infrastructure outside the cluster, so it isn't managed by git, the same as kind itself.

## Step 2: Your own certificate authority
Create `gitops/platform/gateway/issuers.yaml`. It's three objects that build on each other:
a self-signed issuer, used once to create a CA certificate, which then backs a CA issuer
that signs everything else.
```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: selfsigned
spec:
  selfSigned: {}
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: homelab-ca
  namespace: cert-manager
spec:
  isCA: true
  commonName: homelab-ca
  secretName: homelab-ca
  duration: 87600h        # 10 years
  privateKey: { algorithm: ECDSA, size: 256 }
  issuerRef: { name: selfsigned, kind: ClusterIssuer }
---
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: homelab-ca
spec:
  ca:
    secretName: homelab-ca
```
**What it does:**
- A *ClusterIssuer* is an `Issuer` (A11) that isn't namespaced, so Certificates in any
  namespace can use it.
- The Certificate has `isCA: true`, so the result is allowed to sign other certificates.
  `privateKey` picks a 256-bit ECDSA key, which is smaller and faster than RSA. The
  certificate and key are stored in the Secret `homelab-ca`.
- The second ClusterIssuer uses `ca:`, meaning "sign with the CA certificate and key in
  this Secret". For a ClusterIssuer, that Secret is looked up in cert-manager's own
  namespace, which is why the Certificate is created in `cert-manager`.

## Step 3: The Gateway and its certificate
Create `gitops/platform/gateway/gateway.yaml`:
```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: gateway
---
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: eg
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: wildcard
  namespace: gateway
spec:
  secretName: wildcard-tls
  dnsNames: ["*.homelab.lab"]
  issuerRef: { name: homelab-ca, kind: ClusterIssuer }
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: main
  namespace: gateway
spec:
  gatewayClassName: eg
  listeners:
  - name: https
    protocol: HTTPS
    port: 443
    hostname: "*.homelab.lab"
    tls:
      mode: Terminate
      certificateRefs: [{ name: wildcard-tls }]
    allowedRoutes:
      namespaces: { from: All }
```
**What it does:**
- The GatewayClass is the same as in C5.
- The Certificate asks your CA for a cert valid for any single-level subdomain of
  `homelab.lab`. `*.homelab.lab` is quoted because a YAML value can't start with `*` unquoted.
- The Gateway's one listener accepts HTTPS on port 443 for names matching the wildcard.
  `tls.mode: Terminate` means the Gateway decrypts the TLS itself, using the cert in
  `wildcard-tls`, and forwards plain HTTP to the backend.
- `allowedRoutes` controls which namespaces' HTTPRoutes may attach to this listener.

## Step 4: A route for Argo CD
Create `gitops/platform/routes/argocd.yaml`:
```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: argocd
  namespace: argocd
spec:
  parentRefs: [{ name: main, namespace: gateway, sectionName: https }]
  hostnames: [argocd.homelab.lab]
  rules:
  - backendRefs: [{ name: argocd-server, port: 80 }]
```
**What it does:** attaches to the Gateway `main` in another namespace, specifically its
listener named `https` (`sectionName`). It matches requests for `argocd.homelab.lab` and
sends them all to the `argocd-server` Service in the route's own namespace.

Argo CD runs in `server.insecure` mode (set in `bootstrap.sh`), so it speaks plain HTTP and
the Gateway handles TLS.

## Step 5: Add them to kustomize and push
Add these three lines to `resources:` in `gitops/platform/kustomization.yaml`:
```yaml
  - gateway/issuers.yaml
  - gateway/gateway.yaml
  - routes/argocd.yaml
```
```bash
kubectl kustomize gitops/platform >/dev/null && echo builds
git add gitops/platform && git commit -m "Gateway with TLS, route for Argo CD" && git push
argocd app get platform --refresh
```
**What it does:**
- The first line builds the kustomization and throws the output away. You only care
  whether it *succeeds*: if it does, `&& echo builds` prints `builds`; if there's a typo,
  you see the error before pushing a broken commit.
- `git add gitops/platform` stages everything under that directory, including the new files
  (which `commit -a` alone would miss). Then commit and push, chained so each runs only if
  the one before succeeded.
- `--refresh` makes Argo CD pick it up straight away.

**Check:**
```bash
kubectl get clusterissuer                    # both READY True
kubectl get certificate -A                   # homelab-ca and wildcard READY True
kubectl -n gateway get gateway main          # PROGRAMMED True, with an ADDRESS
kubectl -n argocd get httproute argocd -o jsonpath='{.status.parents[0].conditions[*].type}'; echo
```
The last line prints the condition types the Gateway reported on the route (`[*]` means
"every item in the list"). You want to see `Accepted` and `ResolvedRefs`. To see whether each
one is `True`, use `kubectl -n argocd describe httproute argocd`.

## Step 6: Trust your CA and add the hostname
Your WSL machine doesn't trust `homelab-ca` yet. Add it to the system trust store:
```bash
kubectl -n cert-manager get secret homelab-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > ~/homelab-ca.crt
sudo cp ~/homelab-ca.crt /usr/local/share/ca-certificates/homelab-ca.crt
sudo update-ca-certificates
```
**What it does:**
- Extracts the CA certificate from the Secret. The key is literally named `ca.crt`, and in
  jsonpath a `.` separates fields, so it's escaped as `ca\.crt`. Only the public certificate
  is copied, not the private key.
- `/usr/local/share/ca-certificates/` is where Ubuntu keeps locally added CAs (files must end
  in `.crt`). `update-ca-certificates` rebuilds the system trust bundle that `curl` and most
  other tools use.

Then point the hostname at the Gateway's address:
```bash
GW_IP=$(kubectl -n gateway get gateway main -o jsonpath='{.status.addresses[0].value}')
echo "$GW_IP argocd.homelab.lab grafana.homelab.lab" | sudo tee -a /etc/hosts
```
**What it does:** saves the Gateway's IP in `GW_IP`, then appends (`tee -a`; without `-a`
it would overwrite the file) a line to `/etc/hosts` mapping both hostnames to it.
`/etc/hosts` is checked before DNS, so this works without a DNS server. Grafana's name is
added now for P2-4.

**Check:**
```bash
curl -s https://argocd.homelab.lab | grep -o '<title>.*</title>'
argocd login argocd.homelab.lab --grpc-web --username admin \
  --password "$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
```
`grep -o` prints only the matching part of the line, here the page title.
`--grpc-web` makes the CLI wrap its gRPC calls in ordinary HTTP requests, which proxies
like the Gateway handle more reliably than raw gRPC.

Both work with no `-k` and no `--insecure`. You can stop the port-forward from P2-1.

The LoadBalancer IP is on Docker's network inside WSL, so a Windows browser may not reach it.
`curl` and the CLI from WSL will.

## Before you move on
1. Why issue certs from your own CA instead of self-signing each one?
2. Why does the wildcard cert live with the Gateway in `gateway`, not with Argo CD in `argocd`?
3. `allowedRoutes: from: All` lets *any* namespace attach a route. How would you limit it to
   namespaces with a certain label? Why might a platform team want that?
4. The Gateway is owned by the platform team and the HTTPRoute by the app team. Which
   problems does that split solve compared with one Ingress object per app?
