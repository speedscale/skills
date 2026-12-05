# The ten readiness families and what each needs

Read on demand from [local.md](local.md) step 4 and [cluster.md](cluster.md) step 5. A family with nothing to grade shows
`READINESS_LETTER_NA`: it is left out of the score and never blocks. The
family's `detail` on the report says why in one sentence; quote it rather than
guessing. Roles and floors live in the `readiness` section of the test config
(the Readiness tab of the test config editor in the dashboard).

| Family (`family` on the report) | Default role | Grades from | Local replay | n/a until |
| --- | --- | --- | --- | --- |
| Regression (`READINESS_FAMILY_REGRESSION`) | Blocks below B | Assertion pass rate | Yes | The test config runs assertions |
| Performance (`..._PERFORMANCE`) | Advises | The headline latency percentile against its goal, capped by the error rate | Yes | The test config has a report-wide latency goal, or the recording has a p99 |
| Mock fidelity (`..._MOCK_FIDELITY`) | Blocks below B | Responder match rate | With `--mocks-out` | The replay mocks at least one dependency |
| Data layer (`..._DATA_LAYER`) | Advises | SQL statement or database mock match rate | With `--mocks-out` | The replay touches a database |
| Runtime health (`..._RUNTIME_HEALTH`) | Advises | Restarts, OOM kills and readiness waits on the workload | No, cloud only | The replay runs in a Kubernetes cluster |
| Trend (`..._TREND`) | Advises | Families that fell since the previous graded report | No, cloud only | A previous graded report of the same service and image tag exists in the trend window (14 days by default) |
| Spec adherence (`..._SPEC_ADHERENCE`) | Off | Share of replayed calls that conform to the service's contract | With `--spec`, or the contract at `proxymock/applications/<workload>.openapi.yaml` | An OpenAPI 3.x document or protobuf schema is attached to the service, and the role is switched on |
| Security (`..._SECURITY`) | Off | Worst open severity among static checks on every replayed HTTP call | Yes | The role is switched on; the auth probe is a separate opt-in |
| Coverage (`..._COVERAGE`) | Off | Share of production call volume on endpoints the replay exercised | No, cloud only | The service has recorded traffic in the coverage window (14 days by default), and the role is switched on |
| Resilience (`..._RESILIENCE`) | Off | Share of faulted requests the service handled within the chaos bounds | With chaos rules and `--mocks-out` | The test config has chaos rules, the replay mocks the dependency, and a rule fires |

A test config can change any role or floor, so read `role` and `floor` on the
family in `report.readiness.families` for what applied to a given report.

## What recurring runs change

- **Trend** starts grading on the second run of the same image tag. Nothing to
  set up.
- **Coverage** compares each replay with the traffic recorded before it, so a
  schedule that snapshots fresh traffic keeps the comparison current. A pinned
  snapshot drifts away from production over time and Coverage will say so.
- **Performance** gives an A only when the percentile is at most 5% over the
  previous graded report, so a slow creep shows as a B before it misses a goal.

## Switching a family on

Each of these changes the service or its test config. Ask first, one at a time.

| Family | What to do | Watch out |
| --- | --- | --- |
| Spec adherence | Find the service's OpenAPI document in the repository. Locally: copy it to `proxymock/applications/<service>.openapi.yaml`. In the cloud: `proxymock cloud push snapshot --spec <file> --workload <service>` with the snapshot being pushed, or the Contract section of the service page. Then switch the role on. | Attaching replaces the service's current contract for every later replay, not only this one. GraphQL contracts are refused. |
| Security | Switch the role on in the test config. | The letter is the worst open finding, not a rate: one leaked credential is an F. The auth probe re-sends authenticated requests with the credential removed, so it changes what the replay sends; leave it off unless the user asks. |
| Coverage | Switch the role on. | A low letter means the snapshot is too narrow, not that the code is wrong. The fix is a wider snapshot window. |
| Resilience | Add chaos rules to the test config ([`proxymock-chaos-mock`](../../proxymock-chaos-mock/SKILL.md) for the rule syntax and a local trial), then switch the role on. | Chaos makes dependencies fail on purpose, so Regression usually drops in the same run. Give chaos its own test config and its own schedule (`validate-<service>-chaos`, weekly) rather than adding it to the daily one. |

A family that blocks decides the verdict. Start a newly switched-on family as
Advises, read two or three runs, then ask whether it should block.
