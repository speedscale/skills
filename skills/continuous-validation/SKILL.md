---
name: continuous-validation
description: Set up recurring validation of one service against its recorded traffic, graded on the Speedscale readiness scorecard (Regression, Performance, Mock fidelity, Data layer, Spec adherence, Security, Resilience, and in a cluster also Runtime health, Trend and Coverage). Two phases. Phase 1 (local) needs no cluster, no Speedscale operator and no prior capture - it can start from the code, a spec, an API collection or an existing load test (k6, Gatling, JMeter, Locust); the app runs on this machine or in CI behind proxymock mocks, a local replay is graded and fails the build on Not ready, and a CI pipeline runs it on every change and nightly. Phase 2 (cluster) installs the operator or writes the install request for whoever can, reuses everything phase 1 left in the repository, and adds a Speedscale schedule that replays fresh traffic against the deployed workload. Use when the user asks to "validate this service regularly", "keep testing it automatically", "run the replay every night", "schedule a replay", "add a readiness gate to CI", "set up continuous validation", or "turn our load test into a regression gate", or pastes a Speedscale dashboard prompt about recurring validation. Hands off to record-traffic, proxymock-regression-test, run-snapshot-replay, tune-snapshot-replay, improve-mock-match-rate, install-speedscale and analyze-replay-report.
argument-hint: <service> [--phase local|cluster] [--snapshot <id>] [--cluster <name> -n <namespace> --workload <name>] [--every nightly|"<cron>"]
---

# Validate a service continuously

Set the loop up once and leave it running. You are not the loop: your session
ends, so the recurring runs have to live somewhere that keeps going without
you, the repository's CI pipeline or a Speedscale schedule.

| | Phase 1: local | Phase 2: cluster |
| --- | --- | --- |
| Needs | The service's code (this repository), a way to start it, and proxymock. No Speedscale capture is needed: the first recording can come from an existing load test, an API collection, a spec or the code | Phase 1's files if they exist, the Speedscale operator in the cluster, a Speedscale login with the Maintainer role |
| What replays | A recording, against the app on this machine or a CI runner, with every dependency mocked | Fresh traffic, against the workload deployed in the cluster |
| When | Every change, and nightly, in the repository's CI pipeline | On a Speedscale schedule, daily by default |
| Graded | 7 families: Regression, Performance, Mock fidelity, Data layer, Spec adherence, Security, Resilience | All 10: adds Runtime health, Trend and Coverage |
| Shows on the dashboard | No. The verdict is in the job log and the exit code | Yes, on the service page's Readiness view |
| Reference | [references/local.md](references/local.md) | [references/cluster.md](references/cluster.md) |

Phase 1 is the default. It catches regressions before they deploy, needs no
one else's help, and leaves the files phase 2 starts from: the recording and
its tuning, the test config with its readiness roles, the spec, and
`proxymock/VALIDATION.md`, a note that records how the service starts and what
it calls. Phase 2 without phase 1 works too, but then it does that discovery
itself.

## 1. Pick the phase

Use the phase the user or the prompt names. Otherwise:

| What you find | Phase |
| --- | --- |
| No `proxymock/VALIDATION.md` in the repository | 1 |
| `proxymock/VALIDATION.md` exists and the user wants the deployed service validated, or names a cluster | 2 |
| The repository is not the service's code and the user cannot point you to it | 2, if a cluster with the operator is reachable; otherwise stop and say so |

Say which phase and why in one line, then read its reference and follow it.

## 2. Read the codebase first

Both phases start here; this is what makes the rest work without questions.
Find, from the code and its docs rather than by asking:

- How the service starts (`Makefile`, `package.json`, `go run`, `docker compose`),
  its port, its health endpoint, and the environment it needs.
- Every outbound dependency: HTTP hosts, databases, queues, caches, and the
  config keys that point the code at them.
- Its API contract: an OpenAPI document, `.proto` files, a GraphQL schema.
- How CI runs: `.github/workflows/`, `.gitlab-ci.yml`, `Jenkinsfile`,
  `.circleci/`, and whether it can run the app (services, Docker).
- In phase 2, the deployment: Helm charts, Kustomize, manifests, and the
  namespace and workload name they create.

Ask only for what the code cannot tell you.

Check the tools once: `proxymock version` and `speedctl version`. A `speedctl`
older than v2.5.1281 does not print the readiness grade, so every report would
look ungraded; upgrade it with [`install-speedscale`](../install-speedscale/SKILL.md)
before reading any verdict. Read `proxymock/VALIDATION.md`
first when it exists; it answers most of these.

## 3. Ask once before anything that runs on its own

Before creating a schedule, changing a pipeline, turning on capture or
installing anything, show the plan in a few lines (what runs, against what,
when, what fails it, what notifies) and wait for a yes. A yes to one is not a
yes to the next. Ask separately before any namespace that looks like
production (`prod`, `production`, `live`).

## Result

End with exactly this block:

```
### Result
- **Ran:** what ran, against what
- **Outcome:** pass, fail, or the headline number
- **Numbers:** the 2 to 4 metrics that matter for this skill
- **Artifacts:** paths the run wrote
- **Next:** one suggested next step, naming the skill or giving a prompt
```

For this skill: **Ran** is the phase and what was set up (the gate command and
pipeline file; the schedule id, cadence and target). **Outcome** is `gate
added`, `scheduled`, `waiting on operator install`, or the step that stopped.
**Numbers** are the first graded run's verdict and score, the families graded
out of ten, and the blocking families below their floor. **Artifacts** are the
files written (`proxymock/VALIDATION.md`, the test config, the gate script, the
pipeline diff, the operator request) and any report or schedule link. **Next**
is phase 2 after phase 1, or the skill that fixes a blocking family. Above the
block, list each family that is not graded with the one thing it needs, and
say exactly what will and will not notify the user.

## Rules

- Never commit, push or open a merge request. Leave the changes for the user.
- Never write an API key, a webhook secret or a password into a file, a
  command or the conversation. Name the CI secret the user has to add.
- One schedule per service, id `validate-<service>`. Never create a second to
  work around a failing one, and never delete or pause one you did not create.
- Never change a test config, a readiness floor or an acceptance to turn a
  verdict to Ready, and never tune on your own to get there: report the
  letters and offer the skill that fixes them.
- Do not stay in the conversation as the loop, and do not poll after the
  first graded run reports.
