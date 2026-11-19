# CKA workbook (exam mode)

Learn each task first with its [guided lesson](../lessons/README.md). Then come back here,
restore a VM snapshot, and do the task again **without the lesson**.

Every task maps to a line in the official CKA curriculum (exam is on **Kubernetes v1.37**,
see [training.linuxfoundation.org](https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/)).
There are **no solutions here on purpose**.

## Rules

1. **Only kubernetes.io/docs, helm.sh/docs and the tool's own `--help`.** That's all the exam
   allows. Don't open the lessons or `cluster/kubeadm/README.md` (they're answer keys) or ask an AI for commands.
2. **Type everything.** No copy-pasting from the docs. The point is muscle memory.
3. **Prefer imperative + `--dry-run=client -o yaml`**, then edit the YAML. Use `kubectl explain`
   instead of guessing field names.
4. **Each task has a "Done when"** you prove with a command, and a **Why** you answer out loud
   (or in `docs/notes/`) before ticking it off.
5. Stuck for 15 minutes? Ask for a *hint*, not the answer.

Domain weights: Troubleshooting 30% · Cluster Architecture, Installation & Config 25% ·
Services & Networking 20% · Workloads & Scheduling 15% · Storage 10%.

Tags like **[CA-2]** point to the curriculum line, listed at the bottom.

---

## Part A — Build it by hand (Cluster Architecture, 25%)

### A1. Infrastructure **[CA-2]**
Launch three Ubuntu 24.04 VMs with Multipass: `cp1` (2 CPU / 3G), `w1` and `w2` (2 CPU / 2G).
Stop the kind cluster's containers first to free RAM.
- **Done when:** each VM can ping the other two by IP, and `curl -I https://pkgs.k8s.io` works from inside.
- **Why:** if `w1` can't reach `cp1`, which layer is at fault: the VM, the bridge, or the WSL host's iptables?
- Snapshot all three as `clean` once they're working.

### A2. Prepare every node **[CA-2] [CA-7]**
On all three nodes, without a script:
- swap off, and kept off after reboot
- kernel modules needed for container networking, loaded now and on boot
- sysctls that let the node forward and bridge pod traffic, persisted
- containerd installed, with its cgroup driver matching kubelet's
- kubeadm, kubelet and kubectl at **v1.36** (one behind the exam), held so apt won't upgrade them
- **Done when:** `systemctl is-active containerd` prints `active`, `sudo crictl info` works, and `kubeadm version` shows 1.36.
- **Why:** What happens if containerd and kubelet use different cgroup drivers? Why is kubelet `activating (auto-restart)` right now, and why is that fine?
- Docs to search: *"Installing kubeadm"*, *"Container Runtimes"*.

### A3. Bootstrap the control plane **[CA-3]**
Run `kubeadm init` on `cp1` with a pod CIDR that won't clash with your VM network. Set up kubeconfig for your normal user.
- **Done when:** `kubectl get nodes` works as your user, *without* sudo.
- **Why:** `cp1` is `NotReady` and CoreDNS is `Pending`. Explain exactly why, citing the node's conditions (`kubectl describe node`).

### A4. CNI **[CA-7] [SN-1]**
Install a CNI yourself (Calico or Cilium) using Helm or its manifest, then join `w1` and `w2`.
- **Done when:** all 3 nodes are `Ready`, and a pod on `w1` can reach a pod on `w2` by pod IP.
- **Why:** What does the CNI write to `/etc/cni/net.d/`, and who reads it, kubelet or containerd? Where did the join token come from, and when does it expire?

### A5. Know the control plane cold **[CA-3] [TS-2]**
Without googling, answer these from the node itself:
- Which process starts the API server, given there's no scheduler yet when it starts? (Look at `/etc/kubernetes/manifests/`.)
- Which flag tells the API server where etcd is? Which certs does it use to talk to etcd?
- When does the API server's cert expire? (There's a kubeadm subcommand for this.)
- With the API server down, how do you list running containers?
- Where is kubelet's config, and which flag points kubelet to it?
- **Done when:** you can explain each one in one sentence, and you've edited a static pod manifest (e.g. adding `--v=2` to the scheduler) and watched kubelet restart it.

### A6. Upgrade 1.36 → 1.37 **[CA-4]**
Upgrade the control plane, then each worker, one at a time, keeping workloads running.
- **Done when:** `kubectl get nodes` shows all on v1.37, and a Deployment with 3 replicas had no fewer than 2 available during the whole upgrade.
- **Why:** Why upgrade kubeadm before kubelet? Why drain? What does `kubeadm upgrade node` do on a worker that `upgrade apply` does on the control plane?
- Docs: *"Upgrading kubeadm clusters"*.

### A7. Node maintenance **[CA-4] [WS-4]**
Drain `w2` while a Deployment, a DaemonSet and a bare pod (no controller) are running on it.
- **Done when:** `w2` is `SchedulingDisabled`, then back to normal after uncordon.
- **Why:** Which flags did drain need, and why? What happened to the bare pod? Did pods move back after uncordon?

### A8. etcd backup and restore **[CA-4]** *(no longer named in the curriculum, but still worth knowing)*
Snapshot etcd, create a namespace `oops`, then restore so that `oops` no longer exists.
- **Done when:** `kubectl get ns oops` returns NotFound after the restore.
- **Why:** Why do you restore to a *new* data dir? What did you change so etcd used it?

### A9. RBAC and a human user **[CA-1]**
Create user `jane` with a client cert signed through the CertificateSigningRequest API (not by hand with the CA key). Jane can only `get/list/watch` pods and services in namespace `team-a`.
- **Done when:** with jane's kubeconfig, `kubectl auth can-i list pods -n team-a` → yes, `-n default` → no, `delete pods -n team-a` → no.
- Also: a ServiceAccount `deployer` in `team-a` that can manage Deployments there. Prove it with `kubectl auth can-i --as=system:serviceaccount:...`.
- **Why:** What's the difference between Role+RoleBinding, ClusterRole+RoleBinding and ClusterRole+ClusterRoleBinding? When would you use the middle one?

### A10. HA control plane, on paper **[CA-5]**
You don't have the RAM for 3 control-plane nodes. Instead, write in `docs/notes/ha.md`:
- stacked vs external etcd, and how many control-plane nodes tolerate one failure (and why it's 3, not 2)
- what `--control-plane-endpoint` is for, and why you must set it at `init` time
- what `kubeadm join --control-plane --certificate-key` does
- *Optional:* if you have spare RAM, add `cp2` behind a load balancer.

### A11. Helm, Kustomize, CRDs and operators **[CA-6] [CA-8]**
- Install metrics-server with Helm with one value overridden. Then upgrade it with a changed value, roll it back, and list its revision history.
- Write a Kustomize base for a small app, with a `prod` overlay that changes replicas, adds a label and uses a different image tag. Apply it with `kubectl apply -k`.
- Install an operator that brings CRDs (e.g. cert-manager). Use `kubectl get crd`, `kubectl explain <crd-kind>.spec` and create one custom resource.
- **Why:** What does `helm template` give you that `helm install` doesn't? Where does Helm store release state?

---

## Part B — Workloads & Scheduling (15%)

- **B1 [WS-1]** Deployment `web` (nginx, 4 replicas, `maxUnavailable: 1`). Update the image, watch the rollout, roll back to revision 1, and annotate the change-cause.
- **B2 [WS-2]** A ConfigMap mounted as a file *and* as env vars. A Secret used as an env var. Change the ConfigMap: which one updates live and which needs a restart?
- **B3 [WS-3]** HPA on `web` at 50% CPU, min 2, max 6, using metrics-server from A11. Generate load and watch it scale.
- **B4 [WS-4]** Liveness, readiness and startup probes. Break the readiness probe and show the pod drop out of the Service's endpoints.
- **B5 [WS-5]** Pin a pod to `w1` with node affinity. Taint `w2` and give a pod a matching toleration. Add a LimitRange and a ResourceQuota to `team-b`, then show a pod being rejected.
- **B6 [WS-5]** Make a static pod on `w1` by hand. Why can't you delete it with kubectl?

## Part C — Services & Networking (20%)

- **C1 [SN-3]** Expose `web` as ClusterIP, NodePort, then LoadBalancer. Why does LoadBalancer stay `<pending>`, and what would fix it on bare VMs? Look at the EndpointSlices.
- **C2 [SN-6]** From a busybox pod, resolve `web`, `web.default`, and the FQDN. Find the CoreDNS ConfigMap and add a custom host entry.
- **C3 [SN-2]** Default-deny ingress in `team-b`, then allow only pods labelled `role=frontend` from `team-a` on port 80. Prove both what's allowed and what's denied. (Needs a CNI that enforces policies; Flannel doesn't.)
- **C4 [SN-5]** Install an Ingress controller and route `/app1` and `/app2` to two Services.
- **C5 [SN-4]** Install Gateway API CRDs and an implementation. Create a Gateway and an HTTPRoute that splits traffic 80/20 between two Services.

## Part D — Storage (10%)

- **D1 [ST-3]** A hostPath PV and a PVC that binds to it. Write data, delete the pod, re-create it and show the data survived.
- **D2 [ST-2]** Change the reclaim policy and delete the PVC. What state is the PV in, and how do you reuse it?
- **D3 [ST-1]** Install local-path-provisioner and make it the default StorageClass. Create a PVC with no PV and watch one get provisioned. What does `WaitForFirstConsumer` change?

## Part E — Troubleshooting (30%), the biggest domain

- **E1 [TS-1..5]** Do every drill in [../break-fix](../break-fix/README.md). Have someone else (or `break.sh`) break things so you don't know what changed. **Target: under 10 minutes each.** Cover up the "Where to look" column.
- **E2 [TS-3]** `kubectl top nodes` / `top pods --sort-by=memory`. Find the heaviest pod in the cluster.
- **E3 [TS-4]** Logs from a crashed container's previous run, from one container in a multi-container pod, and from kubelet when the API server is down.
- Write up anything that took more than 15 minutes in `docs/incidents/`.

---

## Exam-day habits, practised from day one
- `alias k=kubectl`, `export do="--dry-run=client -o yaml"`, plus `source <(kubectl completion bash)`.
- Every exam task starts with a context switch. Practise `kubectl config use-context` between `kind-lab` and the kubeadm cluster.
- Time yourself: 2 hours for roughly 15–20 tasks. Skip anything that's taking more than 8 minutes and come back to it.

## Curriculum key (v1.37)

| Tag | Competency |
|---|---|
| CA-1 | Manage role based access control (RBAC) |
| CA-2 | Prepare underlying infrastructure for installing a Kubernetes cluster |
| CA-3 | Create and manage Kubernetes clusters using kubeadm |
| CA-4 | Manage the lifecycle of Kubernetes clusters |
| CA-5 | Implement and configure a highly-available control plane |
| CA-6 | Use Helm and Kustomize to install cluster components |
| CA-7 | Understand extension interfaces (CNI, CSI, CRI, etc.) |
| CA-8 | Understand CRDs, install and configure operators |
| WS-1 | Application deployments, rolling updates and rollbacks |
| WS-2 | Use ConfigMaps and Secrets to configure applications |
| WS-3 | Configure workload autoscaling |
| WS-4 | Primitives for robust, self-healing application deployments |
| WS-5 | Configure Pod admission and scheduling (limits, node affinity, etc.) |
| SN-1 | Understand connectivity between Pods |
| SN-2 | Define and enforce Network Policies |
| SN-3 | Use ClusterIP, NodePort, LoadBalancer service types and endpoints |
| SN-4 | Use the Gateway API to manage Ingress traffic |
| SN-5 | Know how to use Ingress controllers and Ingress resources |
| SN-6 | Understand and use CoreDNS |
| ST-1 | Implement storage classes and dynamic volume provisioning |
| ST-2 | Configure volume types, access modes and reclaim policies |
| ST-3 | Manage persistent volumes and persistent volume claims |
| TS-1 | Troubleshoot clusters and nodes |
| TS-2 | Troubleshoot cluster components |
| TS-3 | Monitor cluster and application resource usage |
| TS-4 | Manage and evaluate container output streams |
| TS-5 | Troubleshoot services and networking |
