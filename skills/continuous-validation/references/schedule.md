# Speedscale schedule: create, verify, change, remove

Read on demand from [cluster.md](cluster.md) step 6. `$S` is this skill's directory. A
schedule is a cron job in Speedscale cloud: an ordered list of tasks and a cron
expression. Creating or replacing one needs the Maintainer role.

## The file

Start from [cron-job.json](cron-job.json) and replace every upper-case
placeholder. It snapshots the last 24 hours of the service's traffic, then
replays that snapshot against the workload.

| Field | Value | Notes |
| --- | --- | --- |
| `id` | `validate-<service>` | The schedule's name and its key. The same id replaces the schedule. |
| `service` | The service name as the dashboard shows it | Required. With no filter of its own, the snapshot task selects this service's traffic. |
| `cronExpression` | Five fields, for example `0 7 * * *` | Daily at 07:00. `0 7 * * 1-5` is weekdays, `0 * * * *` hourly. |
| `timeZone` | A tz database name, default `UTC` | Use the user's zone when they gave a local time. |
| `tasks[].snapshot.relativeStart` | How far back the snapshot window starts, in seconds: `86400s` | Must be greater than zero. Match the cadence: a daily run takes the last day. |
| `tasks[].snapshot.relativeEnd` | How far back it ends: `0s` is now | Must be less than `relativeStart`. |
| `tasks[].replay.request.clusterName` | The registered cluster | From `speedctl infra inspectors`, or the proven report's `k8sClusterName` tag. |
| `...replayNamespace`, `replayWorkloadName`, `replayWorkloadType` | The workload to test | All three are required. Write the type as `speedctl infra workloads -n <namespace> --cluster <cluster>` prints it, for example `deployment`. |
| `...replayTestConfigId` | `validate-<service>`, pushed in cluster.md step 4 | Required. It decides load, goals, mocks and readiness roles. |
| `...replayTimeout` | Optional, for example `1800s` | Leave room for the workload to restart. |

The replay task has no `snapshotId`: the schedule gives it the snapshot the
task before it just made. To replay one pinned snapshot instead, remove the
snapshot task and set `snapshotId` on the replay request. A pinned snapshot
isolates code changes from traffic changes, but Coverage will drift.

Take the cluster, namespace and workload from the report proven in
[cluster.md](cluster.md) step 5 rather than typing them:

```bash
speedctl get report <report-id> | jq '.report.tags | {k8sClusterName, ns, workload}'
```

## Notification (optional)

Add a third task only when the user gave a destination. A webhook:

```json
{ "notify": { "triggerOn": "NT_ON_FAILURE", "webhook": { "url": "<url>" } } }
```

or an email: `{ "notify": { "triggerOn": "NT_ON_FAILURE", "email": { "recipients": ["<address>"] } } }`.

- `NT_ON_FAILURE` fires when an earlier task recorded an error: the snapshot
  window held no traffic, or the replay ended in Error or was canceled. A
  replay that ends Passed or Missed Goals counts as completed, so a Not ready
  verdict does not trigger it. `NT_ALWAYS` fires on every run and
  `NT_ON_SUCCESS` when no task errored.
- The webhook body is JSON with `status`, `failed_tasks`, `report_id`,
  `report_url` and `schedule_url`. Slack and similar services need
  `messageTemplate`, which turns the body into `{"text": "<rendered>"}`.
- A webhook URL is often a secret, and so is an authorization header. Ask the
  user to add those in the dashboard's schedule editor instead of writing them
  to a file in the repository.

## Create or replace

```bash
speedctl get cron-jobs | jq -r '.jobs[] | [.id, .service, .cronExpression, .lastRun] | @tsv'   # is validate-<service> there already?
speedctl put cron-job proxymock/schedules/validate-<service>.json --run-now
```

`put` validates the file first and says which field is wrong. `--run-now`
starts one run immediately in addition to the schedule. The schedule opens at
`https://<app host>/schedules/validate-<service>`.

## Verify the first run

```bash
$S/scripts/check-readiness.sh --schedule validate-<service> --wait 60m
```

It finds the run by the name the schedule gives its snapshot,
`cron-validate-<service>`. A schedule that replays a pinned snapshot takes no
snapshot of its own, so pass `--snapshot <snapshot-id>` instead. It waits for the report to finish and be graded, prints
the verdict and each family's letter as one JSON object, and exits:

| Code | Meaning | What to do |
| --- | --- | --- |
| 0 | Ready | Report the letters. |
| 1 | Not ready | Report the blocking families. The schedule stays; the verdict is the point. |
| 3 | No graded run | No report yet (the snapshot task may have failed with no traffic in the window), or a report with no readiness block. Open the schedule's page for the task log. |
| 4 | The replay ended in Error or was canceled | [`analyze-replay-report`](../../analyze-replay-report/SKILL.md) on the report id it printed. |
| 124 | Still running when the wait ran out | Say so and give the report id; do not keep polling. |

Compare the letters with the replay proven in cluster.md step 5. The schedule starts its
replay from the test config alone, so a family that had a letter there and is
n/a here (Mock fidelity is the usual one) means the test config does not carry
what the proven replay was started with. Report that as a finding and ask how
to proceed; do not edit the test config to hide it.

## Change, pause, remove

- **Change:** edit the file and `put` it again. `speedctl get cron-job <id>`
  prints the stored job.
- **Pause:** set `"inactive": true` and `put` it again.
- **Remove:** `speedctl delete cron-job validate-<service>`, after asking.

## Limits worth saying out loud

- The snapshot task fails when the window has no traffic for the service. A
  service that is quiet at night needs a window that reaches back into the day.
- Each run restarts the workload under test. Schedule it for a quiet hour and
  never against a namespace other teams depend on without asking.
- `check-readiness.sh --schedule` looks at the 200 newest reports of the
  tenant. On a busy tenant, run it soon after the schedule's hour.
