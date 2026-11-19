# A9: RBAC and a human user

> Workbook task A9 · Curriculum CA-1 · Run on: `cp1`

**In this section you will learn** how Kubernetes identifies people (client certificates;
there's no user object), how to get a certificate signed through the CertificateSigningRequest
API, and how Roles and RoleBindings grant permissions. You'll create a read-only user
`jane` and a ServiceAccount `deployer`, then prove what each one can and can't do.

Work in a scratch directory: `mkdir -p ~/rbac && cd ~/rbac`.

## Step 1: Jane makes a key and a signing request
To Kubernetes, the user's name is the certificate's CN (Common Name) and their groups are
its O (Organization) fields:
```bash
kubectl create namespace team-a
openssl genrsa -out jane.key 2048
openssl req -new -key jane.key -out jane.csr -subj "/CN=jane/O=team-a-readers"
```

## Step 2: Submit it to the cluster and approve it
```bash
cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: jane
spec:
  request: $(base64 -w0 jane.csr)
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 86400
  usages: [client auth]
EOF
kubectl get csr jane
kubectl certificate approve jane
kubectl get csr jane -o jsonpath='{.status.certificate}' | base64 -d > jane.crt
```
**Check:** `openssl x509 -in jane.crt -noout -subject -issuer -enddate` shows CN=jane,
issued by `kubernetes`, expiring in 24h.

## Step 3: Give jane read access to team-a only
```bash
kubectl create role pod-reader -n team-a --verb=get,list,watch --resource=pods,services
kubectl create rolebinding jane-read -n team-a --role=pod-reader --user=jane
```
**Check without a kubeconfig** by impersonating her:
```bash
kubectl auth can-i list pods -n team-a --as=jane     # yes
kubectl auth can-i list pods -n default --as=jane    # no
kubectl auth can-i delete pods -n team-a --as=jane   # no
```

## Step 4: Build jane's kubeconfig
A kubeconfig has three parts: a **cluster** (server address and CA), a **user** (credentials)
and a **context** that pairs them, optionally with a default namespace:
```bash
kubectl config set-cluster kubernetes --server=https://<cp1-ip>:6443 \
  --certificate-authority=/etc/kubernetes/pki/ca.crt --embed-certs=true --kubeconfig=jane.kubeconfig
kubectl config set-credentials jane --client-certificate=jane.crt --client-key=jane.key \
  --embed-certs=true --kubeconfig=jane.kubeconfig
kubectl config set-context jane --cluster=kubernetes --user=jane --namespace=team-a --kubeconfig=jane.kubeconfig
kubectl config use-context jane --kubeconfig=jane.kubeconfig
```
**Check, as jane for real:**
```bash
kubectl --kubeconfig=jane.kubeconfig get pods            # works (empty list)
kubectl --kubeconfig=jane.kubeconfig get pods -n default  # Forbidden
kubectl --kubeconfig=jane.kubeconfig auth whoami
```

## Step 5: A ServiceAccount for automation
Apps and CI pipelines use ServiceAccounts, not certificates:
```bash
kubectl create serviceaccount deployer -n team-a
kubectl create role deployer -n team-a --verb=get,list,watch,create,update,patch,delete --resource=deployments
kubectl create rolebinding deployer -n team-a --role=deployer --serviceaccount=team-a:deployer
```
**Check:**
```bash
kubectl auth can-i create deployments -n team-a --as=system:serviceaccount:team-a:deployer   # yes
kubectl auth can-i create deployments -n default --as=system:serviceaccount:team-a:deployer  # no
kubectl auth can-i delete pods -n team-a --as=system:serviceaccount:team-a:deployer          # no
```

## Before you move on
1. Explain when you'd use each: Role + RoleBinding, ClusterRole + RoleBinding,
   ClusterRole + ClusterRoleBinding. Give a real example for the middle one.
2. Rewrite step 3 so jane's access comes from her **group** `team-a-readers` instead of her
   username. Which flag changes?
3. How would you revoke jane's access before her cert expires? (Hint: you can't revoke the
   cert itself.)
4. `deployer` can create Deployments but not Pods. Will its Deployments still create pods?
   Why?

**Exam mode:** create user `bob` who can manage ConfigMaps in `team-b`, using only the
*"Certificates and Certificate Signing Requests"* and *"Using RBAC Authorization"* pages.
