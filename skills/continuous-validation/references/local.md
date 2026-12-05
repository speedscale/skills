# Phase 1: validate locally, no cluster

Read from `SKILL.md` when the phase is local. No operator, no cluster, no
Speedscale schedule. The app runs on this machine and then on a CI runner, its
dependencies are answered by proxymock mocks, and every run is graded on the
readiness scorecard by proxymock itself. `$S` is this skill's directory. Terms
(HIT, MISS, match rate, accuracy) are defined in
[`quality-loop`](../../quality-loop/SKILL.md#terms-used-the-same-way-in-every-skill).

What this phase leaves in the repository, for the user to commit and for phase
2 to start from:

| Path | What it is |
| --- | --- |
| `proxymock/recorded-<service>/` or `proxymock/snapshot-<id>/` | The recording, with its tuning blueprints under `proxymock/blueprints/` |
| `proxymock/testconfigs/validate-<service>.json` | The test config, with readiness roles that make the verdict a gate |
| `proxymock/applications/<service>.openapi.yaml` | The contract, when the repository has one (Spec adherence) |
| `proxymock/validate.sh` | The one command CI runs |
| The pipeline change | Runs it on every change and nightly |
| `proxymock/VALIDATION.md` | What phase 2, a teammate or a DevOps engineer needs to know |

## 1. Get the traffic

In this order:

1. **The prompt names a snapshot** (the dashboard does when the service has a
   complete one): `proxymock cloud pull snapshot <id>`. It lands in
   `proxymock/snapshot-<id>/`. This needs proxymock signed in to the tenant
   ([`install-speedscale`](../../install-speedscale/SKILL.md), CLI and sign-in
   only, no operator).
2. **The repository already has a recording** under `proxymock/recorded-*` or
   `proxymock/snapshot-*` for this service: reuse it.
3. **Neither, and Speedscale has never seen the service:** build the first
   recording from what the repository already has, with the
   [bootstrap workflow](../../quality-loop/references/bootstrap.md) of
   `quality-loop`. `proxymock inventory` ranks the sources it finds. In practice:
   - **An existing load test** (k6, Gatling, JMeter, Locust, Artillery, or any
     script that sends requests to a base URL): point it at proxymock's record
     port and run it once at low volume, one user and one iteration. Its
     requests become the replay; its volume does not matter, the replay sets
     its own. Keep its thresholds: they are the user's latency goals, and
     belong in the test config's goals.
   - **An API collection or capture** (Postman, HAR, GoReplay, WireMock):
     `proxymock import <format> <file>`, then drive the result through a recording.
   - **A contract** (OpenAPI, `.proto`, GraphQL schema): `proxymock generate
     --direction inbound`, with placeholders rewritten from the code.
   - **The code**, always on top: the happy path, validation errors, not found
     and auth failures for each route the other sources miss.

   Every source is a driver, never the baseline: the app runs under
   `proxymock record`, so the recording holds its real responses and every
   dependency it called. Say which sources you found and which you used.

A recording built this way is fabricated input with real responses: say so
in `proxymock/VALIDATION.md`, and replace it with captured traffic once the
service is deployed and captured (phase 2 offers that).

A pulled snapshot is real production traffic. Before suggesting it be
committed, check it for credentials and personal data the way
[`proxymock-regression-test`](../../proxymock-regression-test/SKILL.md) says;
say what you found, and offer DLP redaction or a re-recording from test data
when it is not safe to commit.

## 2. Make a test config that gates on readiness

A local replay is graded on every run, but its verdict only sets the exit code
when the test config's readiness section marks a family as blocking. Create one:

```bash
proxymock test-config new validate-<service> --from regression
```

Then add the readiness section to `proxymock/testconfigs/validate-<service>.json`
(or with the MCP `test_config` tool, action `set`, path `readiness.families`):

```json
"readiness": {
  "families": [
    { "family": "READINESS_FAMILY_REGRESSION", "role": "READINESS_ROLE_BLOCKS_BELOW", "floor": "READINESS_LETTER_B" },
    { "family": "READINESS_FAMILY_MOCK_FIDELITY", "role": "READINESS_ROLE_BLOCKS_BELOW", "floor": "READINESS_LETTER_B" }
  ]
}
```

These are the Speedscale defaults written out; every family not listed keeps
its default role. Validate with `proxymock test-config show validate-<service>`.
Phase 2 pushes this same file to the cloud, so the cloud grades with the same roles.

## 3. Run it once, graded

Start the app behind the mock server, the way
[`run-snapshot-replay`](../../run-snapshot-replay/SKILL.md) local mode
describes (reuse every `--map` the recording used), then replay:

```bash
proxymock replay --in <recording-dir> --test-against <app address> \
  --test-config validate-<service> \
  --mocks-out proxymock/results/mocked-<ts> \
  --out proxymock/results/replayed-<ts> \
  [--spec proxymock/applications/<service>.openapi.yaml]
```

- `--mocks-out` is the mock server's `--out` directory for this run. Without
  it, Mock fidelity, Data layer and Resilience are not graded.
- `--spec` is only needed when the contract is not at the default path. With
  no contract, Spec adherence is n/a.
- The replay prints a READINESS block, a letter per family, and the verdict.
  The same is in `proxymock replay score proxymock/results/replayed-<ts> -o json | jq .readiness`.

Runtime health, Trend and Coverage always read n/a here: they need a cluster
or Speedscale cloud. That is expected; phase 2 adds them.

## 4. Fix what blocks, with the user

Report each family's letter. If a blocking family is below its floor, do not
fix it on your own: say which skill does, and ask.

- Mock fidelity or Data layer low, or any PASSTHROUGH: the mocks miss.
  [`improve-mock-match-rate`](../../improve-mock-match-rate/SKILL.md) first;
  an unanswered dependency also makes responses differ.
- Regression low: responses differ from the recording (IDs, timestamps,
  tokens). [`tune-snapshot-replay`](../../tune-snapshot-replay/SKILL.md).
- Both skills leave their changes under `proxymock/`, which this gate and
  phase 2 pick up.

Then offer the families the repository can light up now, one at a time, each
with a yes ([families.md](families.md)): the contract for Spec adherence, the
Security role, and a chaos test config for Resilience on its own nightly job.

## 5. Write the gate

Hand the command to [`proxymock-regression-test`](../../proxymock-regression-test/SKILL.md)
to make it CI-runnable (starting the app under mocks, waiting for health,
baselines), then save it as `proxymock/validate.sh` with
`--test-config validate-<service>` and `--mocks-out` kept. It must:

- exit nonzero on Not ready, on a failed goal, and when the app or the mock
  server does not start, so a broken setup never reads as a pass;
- write its output under `proxymock/results/` so CI can keep it as an artifact;
- need nothing but the repository, proxymock and the app's own toolchain.

Run it once from a clean shell and show the result.

## 6. Run it on every change and nightly

Show the plan and get a yes (`SKILL.md` step 3), then add one job to the
repository's pipeline, in its own style, with two triggers:

- **every change**: merge requests or pull requests, after build and unit tests;
- **nightly** on the default branch (a `schedule` trigger in GitHub Actions, a
  pipeline schedule in GitLab), or the cadence the user gave.

The job installs proxymock and signs it in from the `SPEEDSCALE_API_KEY` CI
secret the way the [CI guide](https://docs.speedscale.com/proxymock/guides/cicd/)
does, runs `proxymock/validate.sh`, and keeps `proxymock/results/` as an
artifact. Name the secret the user must add; never write a key.

Notification is the pipeline's own: a failed nightly run notifies whoever the
CI system notifies. Say who that is, if the config shows it.

No pipeline in the repository: write `proxymock/validate.sh` anyway, tell the
user it is not running on its own yet, and offer a crontab line or your own
scheduler if your agent has one.

## 7. Leave the note for phase 2

Write `proxymock/VALIDATION.md` from [validation-notes.md](validation-notes.md),
filled in from what you found. Phase 2 reads it instead of rediscovering the
service, and a DevOps engineer can read it to see what the operator is for.

## 8. Report and offer phase 2

The Result block from `SKILL.md`, then one line on what phase 2 adds: the
three cloud-only families, replays of fresh traffic against the deployed
service, and the dashboard's Readiness view. Say what it needs: the Speedscale
operator in the cluster, which the user can install or hand to their DevOps
team with a request phase 2 writes for them.
