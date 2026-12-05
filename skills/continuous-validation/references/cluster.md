# Phase 2: validate the deployed service in its cluster

Read from `SKILL.md` when the phase is cluster. A Speedscale schedule replays
traffic against the workload deployed in the cluster, graded on all ten
families, and every run lands on the service page's Readiness view. `$S` is
this skill's directory.

## 0. Start from phase 1

Read `proxymock/VALIDATION.md` when it exists. It gives the service, its
dependencies, the namespace and workload, the recording, and the test config
`validate-<service>`. Each step below says what it saves you. With no note,
do `SKILL.md` step 2 (read the codebase) and phase 1's step 2 (the test
config) before step 3 here; the rest still applies.

## 1. Is the operator there?

Read-only checks, in this order:

```bash
speedctl infra inspectors                     # clusters registered with the tenant
kubectl config current-context                # only if the user has kube access
speedctl check operator -n speedscale         # only with kube access
```

- The cluster that runs the service is registered: go to step 3.
- It is not, or you cannot tell which cluster runs it: step 2.

Find the cluster from the deployment config, the prompt, or
`proxymock/VALIDATION.md`. Ask only if none of them say.

## 2. Get the operator installed

Pick the path by what the user can do. Ask once, with the two options, when
it is not clear:

**A. The user has cluster access and the rights to install.**
`kubectl auth can-i create clusterrole` says `yes`. Install with
[`install-speedscale`](../../install-speedscale/SKILL.md), cluster mode,
after confirming the kube context. Then step 3.

**B. Someone else runs the cluster (a DevOps or platform team).**
The common case. Do not try to work around missing rights.

1. Write `proxymock/OPERATOR-INSTALL.md` from
   [operator-request.md](operator-request.md), filled in from the repository.
2. If the repository holds the cluster's GitOps config, draft the install
   there as well and show the diff.
3. Give the user a short message to send, naming the file. Example:

   ```
   Could you install the Speedscale operator in <cluster>? Everything you need, including what it changes, the permissions and how to undo it, is in proxymock/OPERATOR-INSTALL.md in <repo>. About 10 minutes. Please send me the clusterName you used.
   ```

4. Stop here with the outcome `waiting on operator install`. Tell the user to
   paste the same prompt again once it is installed; the run resumes at
   step 1, which will find the cluster registered.

Phase 1 keeps running in CI the whole time, so the service is still validated
on every change while the install waits.

## 3. Is the service captured in the cluster?

A schedule that snapshots fresh traffic needs the operator to be capturing
the workload. Check `speedctl get snapshots --service <service>` for recent
snapshots, and with kube access
`proxymock cluster capture status -n <namespace> --workload <workload>`.

- Captured: the schedule takes a fresh snapshot each run (step 6).
- Not captured (always the case when phase 1 bootstrapped its recording): offer
  to turn capture on with
  [`record-traffic`](../../record-traffic/SKILL.md), cluster mode, leaving it
  on when the recording is complete. Until then, the schedule replays a pinned
  snapshot: the phase 1 recording, pushed in step 4.

## 4. Push phase 1's work

Each push needs a yes (`SKILL.md` step 3).

```bash
proxymock cloud push test-config validate-<service>
proxymock cloud push snapshot --in <phase 1 recording dir>   # only when step 3 found no capture
```

- The test config carries the readiness roles phase 1 chose, so the cloud
  grades with the same floors.
- `push snapshot --in` carries the workspace's tuning blueprints with it, so
  mocks and transforms phase 1 tuned apply in the cluster too. Note the
  snapshot id it prints.
- A contract at `proxymock/applications/<service>.openapi.yaml`: offer
  `--spec <file> --workload <service>` on the snapshot push. It becomes the
  service's contract for every later replay, not only this one; say so.

## 5. Prove one cloud replay

Run one replay with [`run-snapshot-replay`](../../run-snapshot-replay/SKILL.md),
cloud mode, against the namespace and workload from step 0, with
`--test-config validate-<service>`. Then read its scorecard:

```bash
$S/scripts/check-readiness.sh --report <report-id> --wait 15m
```

Compare with phase 1's letters in `proxymock/VALIDATION.md`:

- Families graded in both should be close. A family that drops sharply in the
  cluster points at the environment (a dependency the cluster cannot reach, a
  config difference), not the code. Report it.
- Runtime health grades now. Coverage grades when the service has recorded
  production traffic. Trend grades from the second run of the same image tag.

A blocking family below its floor: report it and offer the fixing skill, as in
phase 1. Do not schedule a run that is known to fail unless the user says to.

## 6. Create the schedule

[schedule.md](schedule.md) has the file, the fields and the commands. Use
fresh snapshots when step 3 found capture, otherwise replay the pinned
snapshot from step 4. Then verify the first scheduled run with
`check-readiness.sh` as schedule.md says.

## 7. Say how they will hear about it

- A schedule's notification with the trigger On failure fires when a task
  errors (no traffic in the snapshot window, a replay that ended in Error or
  was canceled). It does **not** fire on Missed Goals or Not ready.
- To act on the verdict, a scheduled CI job runs
  `check-readiness.sh --schedule validate-<service>` after the schedule's hour
  and fails on Not ready ([ci.md](ci.md) section 3). Offer it.
- Every run shows on the service page's Readiness view.
- The phase 1 gate keeps running on every change. Optionally add a post-deploy
  gate ([ci.md](ci.md) section 2).

Update `proxymock/VALIDATION.md`: the phase, the cluster, the schedule id and
cadence, and the first cloud run's letters.
