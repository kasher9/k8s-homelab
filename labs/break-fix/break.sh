#!/usr/bin/env bash
# Breaks the cluster in your current kubectl context. Fix it without reading this file.
set -euo pipefail
echo "Using context: $(kubectl config current-context)"
NS=drill
kubectl create ns $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null

case "${1:-}" in
  1) kubectl -n kube-system scale deploy coredns --replicas=0 ;;
  2) kubectl -n $NS create deploy web --image=nginx:1.99-doesnotexist ;;
  3) kubectl -n $NS create deploy web --image=nginx:1.27 --port=80
     kubectl -n $NS create service clusterip web --tcp=80:80
     kubectl -n $NS patch svc web -p '{"spec":{"selector":{"app":"wbe"}}}' ;;
  4) kubectl -n $NS run hog --image=nginx:1.27 --overrides='{"spec":{"containers":[{"name":"hog","image":"nginx:1.27","resources":{"requests":{"memory":"200Gi"}}}]}}' ;;
  5) kubectl taint nodes -l '!node-role.kubernetes.io/control-plane' drill=1:NoSchedule --overwrite
     kubectl -n $NS create deploy web --image=nginx:1.27 ;;
  6) kubectl -n $NS create deploy web --image=nginx:1.27
     kubectl -n $NS run client --image=busybox:1.37 -- sh -c 'while true; do wget -qO- -T2 web >/dev/null && echo ok || echo FAIL; sleep 3; done'
     kubectl -n $NS create service clusterip web --tcp=80:80
     kubectl -n $NS apply -f - <<YAML
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: lockdown }
spec: { podSelector: {}, policyTypes: [Egress] }
YAML
     ;;
  reset)
     kubectl delete ns $NS --wait=false
     kubectl -n kube-system scale deploy coredns --replicas=2
     kubectl taint nodes --all drill- 2>/dev/null || true
     echo "reset" ; exit 0 ;;
  *) echo "usage: $0 <1-6|reset>"; exit 1 ;;
esac
echo "Drill $1 started. Something in namespace '$NS' (or the cluster) is broken. Go."
