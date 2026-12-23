# CI pipeline: a gate on changes, and a verdict check on a timer

Read on demand from [cluster.md](cluster.md) step 7. `$S` is this skill's
directory. Phase 1 already added the gate on every change
([local.md](local.md) step 6); this page adds the cloud-graded jobs. Find the
pipeline the repository already has (`.github/workflows/`, `.gitlab-ci.yml`,
`Jenkinsfile`, `.circleci/`, `azure-pipelines.yml`, `bitbucket-pipelines.yml`)
and add to it in its own style. Ask which to use when there are several, and
what to use when there is none.

Every job below needs `SPEEDSCALE_API_KEY` as a CI secret: proxymock runs
without an account on a developer's machine but refuses to in CI. Ask the user to add
it; never write the key into a file, a command or the conversation. In the
job, `proxymock init --api-key "$SPEEDSCALE_API_KEY"` signs the CLI in.

## 1. Gate every change (phase 1)

`proxymock/validate.sh`, from [local.md](local.md). It needs no cluster, is
graded on seven families, and fails on Not ready. Keep it: the jobs below add
to it, they do not replace it.

## 2. Gate a deploy on the readiness verdict (graded)

After the pipeline deploys to a test environment in a registered cluster, start
a cloud replay against the deployed workload and read its scorecard:

```bash
REPORT_ID=$(proxymock cloud replay --cluster <cluster> -n <namespace> --workload <workload> \
  --snapshot-id <snapshot-id> --test-config <config> --output json | jq -r '.reportID')
proxymock cloud replay status "$REPORT_ID" --wait --timeout 30m || true
$S/scripts/check-readiness.sh --report "$REPORT_ID" --wait 10m
```

- `cloud replay status --wait` exits 1 on Missed Goals. Goals and readiness are
  two gates: the `|| true` lets the readiness verdict decide. Drop it to fail
  on either.
- `check-readiness.sh` exits 0 on Ready and 1 on Not ready. The scripts ship
  with the skill, not with the repository: copy `check-readiness.sh` into the
  repository (for example `ci/check-readiness.sh`) so the pipeline has it.
  It needs `speedctl` and `jq` in the job image.
- Pin the snapshot for this gate. A fixed recording means a changed verdict
  came from the change being deployed.
- Trend compares builds with the same image tag, and the operator records the
  tag from the workload. Deploy an image with a real tag, not `latest`.

## 3. Check the schedule's verdict on a timer

A Speedscale schedule does not alert on Not ready (see [cluster.md](cluster.md) step 7). A
scheduled pipeline can, a little after the schedule's own hour:

```bash
$S/scripts/check-readiness.sh --schedule validate-<service> --since "$(date -u +%Y-%m-%dT00:00:00Z)"
```

`--since` at the start of today keeps yesterday's run from passing for a run
that never happened: with no run today the script exits 3 and the job fails.
Use the pipeline's own scheduled trigger (a `schedule` trigger in GitHub
Actions, a pipeline schedule in GitLab) and its own failure notifications.

## What to leave the user with

- The diff of the pipeline file, not committed.
- The secret they need to add, by name.
- Which of the three jobs you added, and for each one whether it is graded.
