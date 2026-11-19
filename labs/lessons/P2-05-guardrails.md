# P2-5: Prove the guardrails work

> Roadmap: Phase 2, "Prove NetworkPolicies work" and "Switch a Kyverno policy from Audit to Enforce" · Needs: P2-4

**In this section you will learn** how to *show* that a platform's isolation actually works,
not just that the YAML exists. You'll use Hubble to watch Cilium drop traffic between teams
and see which policy dropped it, then move a Kyverno policy from reporting violations to
blocking them, after checking it won't break anything.

## Part 1: NetworkPolicies, seen through Hubble

### Step 1: Try to cross the boundary
From team-b, try to reach team-a's podinfo:
```bash
kubectl -n team-b run probe --image=busybox:1.37 --rm -it --restart=Never -- \
  wget -qO- -T3 http://podinfo.team-a:9898
```
**Check:** it times out. But a timeout alone doesn't prove *why*. It could be DNS, a typo or a
crashed pod.

### Step 2: Ask Cilium what it dropped
Each Cilium agent sees the flows on its own node, and the `hubble` CLI is built into the
agent. Ask every node:
```bash
for p in $(kubectl -n kube-system get pods -l k8s-app=cilium -o name); do
  kubectl -n kube-system exec $p -c cilium-agent -- hubble observe --verdict DROPPED --namespace team-b --last 5
done
```
Find your probe's flow. Note the **direction** (`EGRESS` or `INGRESS`) and the reason.

**Check:** you can say which namespace's policy dropped it, and why it was that one and not
team-a's.

### Step 3: Same test from outside both teams
```bash
kubectl run probe --image=busybox:1.37 --rm -it --restart=Never -- wget -qO- -T3 http://podinfo.team-a:9898
```
Run the Hubble loop again with `--namespace team-a`. **Check:** this time the drop is on the
other side. Which one?

### Step 4 (optional): The Hubble UI
```bash
kubectl -n kube-system port-forward svc/hubble-ui 12000:80
```
Open http://localhost:12000, pick `team-a`, re-run the probes and watch the red lines appear.

## Part 2: Kyverno from Audit to Enforce

### Step 5: See what's being reported
```bash
kubectl get clusterpolicy
kubectl get policyreport -n team-a
kubectl -n team-a run sloppy --image=nginx
kubectl get policyreport -n team-a -o wide
```
`sloppy` was **allowed**, because the policies are in Audit mode, but it now shows up as a
failure in the report.

Look at `podinfo`'s report result for `require-requests-limits`, and at `sloppy`'s. `sloppy`
has no `resources:` at all. Work out why it might still pass that policy. Hint: what else in
team-a touches pods at admission time?

### Step 6: Clean up first, then enforce
Never switch to Enforce while there are violations, or you'll block running workloads the
next time they're updated. Delete the offender and confirm the report is clean:
```bash
kubectl -n team-a delete pod sloppy
kubectl get policyreport -A -o jsonpath='{range .items[*]}{.metadata.namespace}{" fail="}{.summary.fail}{"\n"}{end}' | grep -v 'fail=0'
```
**Check:** that prints nothing, meaning no namespace has failures.

Now edit `gitops/platform/policies/disallow-latest-tag.yaml`. Delete the
`validationFailureAction: Audit` line, and set the action on the rule's `validate` block
instead, which is the current Kyverno style:
```yaml
      validate:
        failureAction: Enforce
        message: ...
```
Push and refresh the platform app.

### Step 7: Prove it blocks
```bash
kubectl -n team-a run sloppy --image=nginx                  # denied
kubectl -n team-a create deployment sloppy --image=nginx    # also denied
kubectl run sloppy --image=nginx && kubectl delete pod sloppy   # allowed: default isn't a tenant namespace
```
**Check:** the first two fail with your policy's message, and the third works.

## Before you move on
1. In step 2, the drop happened on team-b's side. What in team-b's policy caused it, and why
   is denying egress by default a good idea?
2. The policy is written for `Pod`, yet the Deployment was rejected too. How? Look for
   `autogen` in `kubectl get clusterpolicy disallow-latest-tag -o yaml`.
3. Why roll out a policy in Audit first, even when you're sure it's right?
4. An image pinned to `nginx:1.27` can still change under you. What would pin it fully, and
   what Kyverno feature could require that?
