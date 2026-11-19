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
**What it does:**
- `create namespace` makes the namespace jane will get access to.
- `openssl genrsa` generates a 2048-bit RSA private key. This is jane's secret and never
  leaves her machine.
- `openssl req -new` creates a *certificate signing request* (CSR): her public key plus the
  identity she's asking for, signed with her private key to prove she holds it. `-subj`
  sets that identity inline instead of prompting you for each field.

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
**What it does:**
- `cat <<EOF | kubectl apply -f -` feeds the heredoc YAML to kubectl; `-f -` means "read
  the manifest from stdin". This is a quick way to apply YAML without saving a file.
- `$(base64 -w0 jane.csr)` is expanded by the shell before kubectl sees it: the CSR file,
  base64-encoded on one line (`-w0` disables line wrapping), because the API stores it as
  a base64 string.
- `signerName: kubernetes.io/kube-apiserver-client` asks for a certificate the API server
  will accept for logging in. `expirationSeconds: 86400` is 24 hours. `usages: [client auth]`
  restricts it to authenticating as a client.
- `get csr jane` shows it as `Pending`. `certificate approve` approves it, and the
  controller manager signs it with the cluster CA.
- The signed certificate appears in `.status.certificate`, base64-encoded; `base64 -d`
  decodes it into `jane.crt`.

**Check:** `openssl x509 -in jane.crt -noout -subject -issuer -enddate` shows CN=jane,
issued by `kubernetes`, expiring in 24h. (`x509` reads a certificate, `-noout` skips
printing the encoded cert itself, and the other flags pick which fields to show.)

## Step 3: Give jane read access to team-a only
```bash
kubectl create role pod-reader -n team-a --verb=get,list,watch --resource=pods,services
kubectl create rolebinding jane-read -n team-a --role=pod-reader --user=jane
```
**What it does:**
- A *Role* is a list of allowed actions in one namespace: here, the read verbs (`get` one,
  `list` many, `watch` for changes) on pods and services.
- A *RoleBinding* grants a Role to someone, in that same namespace. `--user=jane` matches
  the CN in her certificate.

**Check without a kubeconfig** by impersonating her:
```bash
kubectl auth can-i list pods -n team-a --as=jane     # yes
kubectl auth can-i list pods -n default --as=jane    # no
kubectl auth can-i delete pods -n team-a --as=jane   # no
```
**What it does:** `auth can-i <verb> <resource>` asks the API server whether a request
would be allowed, and prints `yes` or `no`. `--as=jane` makes your admin account
*impersonate* jane for that one request, so you can test her permissions without her
credentials.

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
**What it does:**
- `--kubeconfig=jane.kubeconfig` on every line makes kubectl write to that file (creating
  it) instead of your own `~/.kube/config`.
- `set-cluster` adds the API server's address and the CA used to verify it.
- `set-credentials` adds jane's certificate and key.
- `--embed-certs=true` copies the file contents into the kubeconfig instead of storing
  paths, so the file works on its own on another machine.
- `set-context` pairs the cluster and user under the name `jane`, with `team-a` as the
  default namespace. `use-context` makes it the active one in that file.

**Check, as jane for real:**
```bash
kubectl --kubeconfig=jane.kubeconfig get pods            # works (empty list)
kubectl --kubeconfig=jane.kubeconfig get pods -n default  # Forbidden
kubectl --kubeconfig=jane.kubeconfig auth whoami
```
`auth whoami` asks the API server who it thinks you are, showing the username and groups
it read from the certificate.

## Step 5: A ServiceAccount for automation
Apps and CI pipelines use ServiceAccounts, not certificates:
```bash
kubectl create serviceaccount deployer -n team-a
kubectl create role deployer -n team-a --verb=get,list,watch,create,update,patch,delete --resource=deployments
kubectl create rolebinding deployer -n team-a --role=deployer --serviceaccount=team-a:deployer
```
**What it does:**
- `create serviceaccount` makes an identity that lives in the cluster (unlike a user). Pods
  can run as it, and tokens can be issued for it.
- The Role allows full management of Deployments in `team-a`.
- `--serviceaccount=<namespace>:<name>` binds the Role to that ServiceAccount.

**Check:**
```bash
kubectl auth can-i create deployments -n team-a --as=system:serviceaccount:team-a:deployer   # yes
kubectl auth can-i create deployments -n default --as=system:serviceaccount:team-a:deployer  # no
kubectl auth can-i delete pods -n team-a --as=system:serviceaccount:team-a:deployer          # no
```
A ServiceAccount's username is always `system:serviceaccount:<namespace>:<name>`, which is
what you impersonate with `--as`.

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
