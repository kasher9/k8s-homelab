# Building a cluster with kubeadm

kind hides the parts of Kubernetes the CKA tests. Do this at least twice.

## VMs
3 Ubuntu 24.04 VMs, run with Multipass inside WSL (needs systemd, snapd, and your
user in the `kvm` group). Sized to leave RAM for a kind cluster on a 16 GB machine.
Give each 4 GB if kind isn't running at the same time.

| Name | Role | CPU / RAM / Disk |
|---|---|---|
| cp1 | control plane | 2 / 3G / 20G |
| w1 | worker | 2 / 2G / 15G |
| w2 | worker | 2 / 2G / 15G |

```bash
# cloud-init.yaml switches apt to a mirror this network can reach (see the file's header)
multipass launch 24.04 -n cp1 -c 2 -m 3G -d 20G --cloud-init cluster/kubeadm/cloud-init.yaml
multipass launch 24.04 -n w1  -c 2 -m 2G -d 15G --cloud-init cluster/kubeadm/cloud-init.yaml
multipass launch 24.04 -n w2  -c 2 -m 2G -d 15G --cloud-init cluster/kubeadm/cloud-init.yaml

multipass list                 # status + IPs
multipass shell cp1            # log in
multipass stop --all           # free up RAM when you're done
multipass start --all
```

Snapshot a good state before breaking things (VMs must be stopped):

```bash
multipass stop --all
for vm in cp1 w1 w2; do multipass snapshot $vm --name clean; done
multipass restore cp1.clean    # roll back one VM
```

Start over: `multipass delete --purge cp1 w1 w2`, then launch again.

**If VMs can't reach each other or the internet:** Docker sets the iptables
FORWARD policy to DROP, and with `br_netfilter` loaded the Multipass bridge
traffic is filtered too. Install [multipass-forward.service](multipass-forward.service)
(instructions at the top of that file).

## Steps (every node)
1. Disable swap, load `overlay` and `br_netfilter`, set `net.ipv4.ip_forward=1`.
2. Install containerd, set `SystemdCgroup = true` in `/etc/containerd/config.toml`.
3. Install `kubeadm`, `kubelet`, `kubectl` from pkgs.k8s.io for one minor version
   *behind* latest, so you can practise upgrading. `apt-mark hold` them.

## Control plane
```bash
sudo kubeadm init --pod-network-cidr=10.244.0.0/16
mkdir -p ~/.kube && sudo cp /etc/kubernetes/admin.conf ~/.kube/config && sudo chown $(id -u):$(id -g) ~/.kube/config
# install a CNI (Cilium or Calico), then:
kubeadm token create --print-join-command   # run the output on each worker
```

## Things to look at afterwards
- `/etc/kubernetes/manifests/` — the static pods that *are* the control plane
- `/etc/kubernetes/pki/` — cluster certs; `kubeadm certs check-expiration`
- `/var/lib/kubelet/config.yaml` and `systemctl status kubelet`
- `crictl ps` — containers when the API server is down

## etcd backup / restore
```bash
ETCDCTL_API=3 etcdctl snapshot save /tmp/etcd.db \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key
etcdutl snapshot restore /tmp/etcd.db --data-dir /var/lib/etcd-restore
# then point the etcd static pod's hostPath at /var/lib/etcd-restore
```
