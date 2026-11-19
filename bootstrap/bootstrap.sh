#!/usr/bin/env bash
# Creates the kind cluster, installs Cilium (CNI) and Argo CD, then hands
# everything else to Argo CD via the root app (if the repo has a git remote).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bootstrap/versions.env"
CLUSTER=homelab
CTX="kind-$CLUSTER"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

step "Preflight"
# kind needs plenty of inotify instances, especially with more than one cluster running.
if [ "$(cat /proc/sys/fs/inotify/max_user_instances)" -lt 512 ]; then
  cat <<MSG
fs.inotify.max_user_instances is too low; the kubelet will fail with "too many open files".
Fix it (and make it permanent):
  echo -e 'fs.inotify.max_user_instances=512\nfs.inotify.max_user_watches=524288' | sudo tee /etc/sysctl.d/99-kind.conf
  sudo sysctl --system
MSG
  exit 1
fi
echo ok

step "Creating kind cluster '$CLUSTER'"
if kind get clusters | grep -qx "$CLUSTER"; then
  echo "already exists, skipping"
else
  kind create cluster --config "$ROOT/cluster/kind/kind-config.yaml"
fi
kubectl config use-context "$CTX" >/dev/null

step "Installing Cilium $CILIUM_VERSION"
helm repo add cilium https://helm.cilium.io >/dev/null 2>&1 || true
helm repo update cilium >/dev/null
helm upgrade --install cilium cilium/cilium --version "$CILIUM_VERSION" \
  --namespace kube-system \
  --set ipam.mode=kubernetes \
  --set operator.replicas=1 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true \
  --wait --timeout 10m
kubectl wait --for=condition=Ready nodes --all --timeout=5m

step "Installing Argo CD (chart $ARGOCD_CHART_VERSION)"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null
helm upgrade --install argocd argo/argo-cd --version "$ARGOCD_CHART_VERSION" \
  --namespace argocd --create-namespace \
  --set dex.enabled=false \
  --set notifications.enabled=false \
  --set 'configs.params.server\.insecure=true' \
  --wait --timeout 10m

# Envoy Gateway's chart is only published to an OCI registry.
kubectl -n argocd apply -f - <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: repo-envoyproxy-oci
  labels:
    argocd.argoproj.io/secret-type: repository
stringData:
  type: helm
  name: envoyproxy
  url: docker.io/envoyproxy
  enableOCI: "true"
YAML

step "Root app"
if grep -rq 'REPO_URL_PLACEHOLDER' "$ROOT/gitops"; then
  cat <<MSG
Skipped: no git remote set yet. Push this repo to GitHub, then run:
  ./bootstrap/set-repo.sh https://github.com/<you>/k8s-homelab.git
  git commit -am "Point Argo CD at repo" && git push
  kubectl apply -f gitops/root-app.yaml
MSG
else
  kubectl apply -f "$ROOT/gitops/root-app.yaml"
fi

step "Done"
PASS=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
cat <<MSG
Argo CD UI:  kubectl -n argocd port-forward svc/argocd-server 8080:80
             http://localhost:8080  (admin / $PASS)
Hubble UI:   kubectl -n kube-system port-forward svc/hubble-ui 12000:80
Tear down:   kind delete cluster --name $CLUSTER
MSG
