# Break-fix drills

Have someone (or `break.sh`) break the cluster, then fix it **without looking
at what was changed**. Time yourself. Write up anything that took >15 min in
`docs/incidents/`.

Drills marked (kind) work on the kind cluster with `./break.sh <n>`.
The rest need the kubeadm cluster.

| # | Break | Symptom you'll see | Where to look |
|---|---|---|---|
| 1 (kind) | Scale CoreDNS to 0 | Pods can't resolve service names | `kubectl -n kube-system get deploy` |
| 2 (kind) | Deployment with a wrong image tag | `ImagePullBackOff` | `kubectl describe pod`, events |
| 3 (kind) | Service selector doesn't match pod labels | Service has no endpoints | `kubectl get endpointslices` |
| 4 (kind) | Pod requests more memory than any node has | Pod stuck `Pending` | `describe pod` → scheduler events |
| 5 (kind) | Taint all workers `NoSchedule` | New pods `Pending` | `kubectl describe node` |
| 6 (kind) | NetworkPolicy denying all egress | App can't reach its database | `kubectl get netpol -A`, Hubble |
| 7 | Typo in `/etc/kubernetes/manifests/kube-apiserver.yaml` | `kubectl` connection refused | `crictl ps -a`, `journalctl -u kubelet` |
| 8 | `systemctl stop kubelet` on a worker | Node `NotReady` | ssh to node, `systemctl status kubelet` |
| 9 | Wrong CA path in kubelet config | Node `NotReady`, TLS errors | `journalctl -u kubelet` |
| 10 | Move `kube-scheduler.yaml` out of manifests | Every new pod `Pending`, no events | `kubectl -n kube-system get pods` |
| 11 | Wrong `--data-dir` for etcd | API server crashloops | etcd static pod, `crictl logs` |
