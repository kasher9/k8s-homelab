# A5: Control plane tour

> Workbook task A5 · Curriculum CA-3, TS-2 · Run on: `cp1`

**In this section you will learn** where every control plane component lives on disk and
how they're started, so that when one breaks in the exam you know exactly where to look.
You'll read the static pod manifests, check certificate expiry, find the kubelet's config,
and edit a manifest to watch the kubelet restart a component.

## Step 1: The static pod directory
```bash
ls /etc/kubernetes/manifests/
```
These four files *are* your control plane. The kubelet watches this directory and runs
whatever pod manifests it finds there, with no API server or scheduler involved.

Open the API server's manifest and find how it reaches etcd:
```bash
sudo grep -E 'etcd' /etc/kubernetes/manifests/kube-apiserver.yaml
```
Note the endpoint flag and the three cert/key flags it uses to talk to etcd.

## Step 2: Certificates
kubeadm created a private certificate authority (CA) for the cluster, plus a certificate
for each component:
```bash
ls /etc/kubernetes/pki/ /etc/kubernetes/pki/etcd/
sudo kubeadm certs check-expiration
```
Note when the component certs expire and when the CA expires. They're different.

## Step 3: The kubelet
The kubelet is not a pod. It's a systemd service, and kubeadm configures it with a
systemd drop-in file:
```bash
systemctl cat kubelet
sudo cat /var/lib/kubelet/config.yaml | grep -E 'staticPodPath|cgroupDriver|clusterDNS' -A1
```
Find the flag in the drop-in that points the kubelet at `config.yaml`.

## Step 4: Containers without the API server
When the API server is down, `kubectl` is useless. `crictl` talks to containerd directly:
```bash
sudo crictl ps
sudo crictl ps --name kube-apiserver
sudo crictl logs $(sudo crictl ps -q --name kube-scheduler) 2>&1 | tail -5
```
Tip: create `/etc/crictl.yaml` containing
`runtime-endpoint: unix:///run/containerd/containerd.sock` to stop the endpoint warnings.

## Step 5: Edit a static pod and watch it restart
First, back up the manifest **outside** the manifests directory. The kubelet runs every
manifest file in that directory, so a backup copy left there gets run as well.
```bash
sudo cp /etc/kubernetes/manifests/kube-scheduler.yaml /root/kube-scheduler.yaml.bak
```
In a second terminal, watch the scheduler:
```bash
watch -n1 'sudo crictl ps --name kube-scheduler'
```
Now edit the manifest and add `- --v=2` to the scheduler's `command:` list:
```bash
sudo vi /etc/kubernetes/manifests/kube-scheduler.yaml
```
**Check:** within ~20 seconds the container ID changes and `CREATED` resets.
`kubectl -n kube-system get pod kube-scheduler-cp1 -o yaml | grep -- --v=2` confirms the flag.

## Before you move on
Answer each in one sentence, from what you saw on the node:
1. What starts the API server, given that no scheduler exists yet when it starts?
2. Which flag tells the API server where etcd is, and which certs does it use?
3. When do the component certs expire? How would you renew them?
4. With the API server down, how do you list running containers and read their logs?
5. Where is the kubelet's config, and which flag points the kubelet to it?
6. You can see `kube-scheduler-cp1` in `kubectl get pods`. If you `kubectl delete` it,
   what happens, and why?

**Exam mode:** redo workbook A5 from memory. Write the answers down before checking the node.
