# P2-2: Working the GitOps way

> Roadmap: Phase 2 · Needs: P2-1 · Run on: WSL, in the repo

**In this section you will learn** what it means in practice that "git is the source of
truth". You'll make a change through git and watch it reach the cluster, change the cluster
by hand and watch Argo CD undo it, delete a file and watch the resource disappear, and roll
back with `git revert`.

## Step 1: See the app-of-apps structure
```bash
argocd app get root
cat gitops/root-app.yaml | grep -A3 'source:'
ls gitops/apps/
```
The structure is:
```
root  ──watches──▶  gitops/apps/*.yaml  (Application objects)
                        ├─ cert-manager    ──▶ Helm chart
                        ├─ kyverno         ──▶ Helm chart
                        ├─ ...
                        └─ platform        ──▶ gitops/platform/ (your own YAML, via kustomize)
```
So adding a component means adding one file to `gitops/apps/`. You never touch Argo CD itself.

## Step 2: A change through git
Raise team-a's pod quota from 20 to 25. Edit `gitops/platform/namespaces/team-a.yaml` and
change `pods: "20"` to `pods: "25"`. Then:
```bash
git commit -am "team-a: raise pod quota to 25"
git push
argocd app get platform --refresh
kubectl -n team-a get resourcequota quota -o jsonpath='{.spec.hard.pods}'; echo
```
Argo CD checks git about every 3 minutes. `--refresh` makes it look now.

**Check:** the quota shows `25`.

## Step 3: Drift, and self-heal
Now change it by hand, as someone might during an incident:
```bash
kubectl -n team-a patch resourcequota quota --type merge -p '{"spec":{"hard":{"pods":"99"}}}'
kubectl -n team-a get resourcequota quota -o jsonpath='{.spec.hard.pods}'; echo
```
Run the second command again a few times over ~10 seconds.

**Check:** it goes back to `25` by itself. That's `selfHeal: true` in `gitops/apps/platform.yaml`.

## Step 4: Pruning
Add a new ConfigMap. Create `gitops/platform/namespaces/team-a-info.yaml`:
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: platform-info
  namespace: team-a
data:
  owner: platform-team
  slack: "#team-a"
```
Add `- namespaces/team-a-info.yaml` to `resources:` in `gitops/platform/kustomization.yaml`,
then commit, push and refresh. **Check:** `kubectl -n team-a get cm platform-info` exists.

Now remove that line from `kustomization.yaml` (you can keep the file), commit, push and
refresh. **Check:** the ConfigMap is gone. That's `prune: true`.

## Step 5: Roll back with git
Undo the quota change from step 2:
```bash
git log --oneline -5
git revert --no-edit <hash-of-the-quota-commit>
git push
argocd app get platform --refresh
```
**Check:** the quota is back to `20`, and `git log` shows both the change and its revert.
Now try Argo CD's own rollback and read the error:
```bash
argocd app rollback platform
```

## Before you move on
1. What does this workflow give you that `kubectl apply` from your laptop doesn't? Think
   about audit trails, review and recovering a cluster from nothing.
2. Why does Argo CD refuse `app rollback` here? Why is `git revert` the better rollback anyway?
3. When might you turn `selfHeal` *off* for an app, temporarily or permanently?
4. What would happen if you deleted `gitops/apps/kyverno.yaml` and pushed? Would anything stop you?
