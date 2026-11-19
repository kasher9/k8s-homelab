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
**Check:**
```bash
kubectl get clusterissuer                    # both READY True
kubectl get certificate -A                   # homelab-ca and wildcard READY True
kubectl -n gateway get gateway main          # PROGRAMMED True, with an ADDRESS
kubectl -n argocd get httproute argocd -o jsonpath='{.status.parents[0].conditions[*].type}'; echo
```

## Step 6: Trust your CA and add the hostname
Your WSL machine doesn't trust `homelab-ca` yet. Add it to the system trust store:
```bash
kubectl -n cert-manager get secret homelab-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > ~/homelab-ca.crt
sudo cp ~/homelab-ca.crt /usr/local/share/ca-certificates/homelab-ca.crt
sudo update-ca-certificates
```
Then point the hostname at the Gateway's address:
```bash
GW_IP=$(kubectl -n gateway get gateway main -o jsonpath='{.status.addresses[0].value}')
echo "$GW_IP argocd.homelab.lab grafana.homelab.lab" | sudo tee -a /etc/hosts
```

**Check:**
```bash
curl -s https://argocd.homelab.lab | grep -o '<title>.*</title>'
argocd login argocd.homelab.lab --grpc-web --username admin \
  --password "$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
```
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
