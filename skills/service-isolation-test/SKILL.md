---
name: service-isolation-test
description: Build an isolation test for a backend service, where the real service runs, recorded client requests are replayed at it, and every database, queue and API it calls is answered from the same recording, with no real backend reachable. Asks where it should run, then builds it on this machine and in CI with proxymock, or in a Kubernetes cluster with Speedscale cloud, and proves the test can fail. Use when users ask for an isolation test of a service, API or microservice, to test it without its dependencies, with mocked backends, or hermetically. For a browser frontend use browser-isolation-test.
argument-hint: <service> [--target local|cluster|both] [--recording <snapshot-id | dir>] [--cluster <name> -n <namespace> --workload <name>]
---

# Service isolation test

An **isolation test** runs the real service, replays recorded client requests
at it, and answers every backend call (databases, caches, queues, other
services, cloud APIs) from the same recording. It fails when a response
changes, when the service makes a call the recording cannot answer, or when it
cannot start.

Speedscale records, mocks, replays and scores. Do not write a mock server, a
stub client or a comparison of your own; a script may read the results a run
writes. Terms (HIT, MISS, PASSTHROUGH) are defined in
[quality-loop](../quality-loop/SKILL.md#terms-used-the-same-way-in-every-skill).

| | Local | Cluster |
| --- | --- | --- |
| Runs | The service, built from this checkout, on this machine or a CI runner | The service's image, deployed in Kubernetes |
| Backends answered by | `proxymock mock` | A responder the Speedscale operator starts beside the workload |
| Needs | proxymock and a way to start the service | The operator, a Speedscale login, a namespace the test may use, and a way to deploy the build under test |
| Results | Files on disk and an exit code | A report in Speedscale cloud, and an exit code |
| Choose it for | A check on every change | The real image, configuration and platform |
| Steps | [references/local.md](references/local.md) | [references/cluster.md](references/cluster.md) |

## 1. Look before asking

Find these from the repository and with read-only commands, so the questions
in step 2 are few and come with real options:

- How the service builds and starts, its ports, protocols, TLS and health
  check.
- Every outbound dependency, its protocol, and the setting that holds its
  address.
- What it needs **at startup**: connections that make it exit on failure,
  files it downloads, migrations.
- What it does **on its own**: polling loops, schedulers, message consumers,
  telemetry, anything computed from the current time.
- How requests are authenticated. Keep authentication on if possible.
- Its API contract, existing tests, CI system, and any recording or replay job
  to copy from.
- Its deployment, if any: manifests, Helm chart, image name, namespace.

```bash
proxymock version
speedctl infra inspectors          # clusters registered with Speedscale, if signed in
kubectl config current-context     # only if kubectl is set up
```

Missing tools: [install-speedscale](../install-speedscale/SKILL.md).

## 2. Ask once

Ask everything in one go, with what you found as the options and a
recommendation. Skip a question the user, the repository or step 1 already
answered, and say what you assumed. Wait for the answers before recording,
deploying or changing anything.

**Always:**

1. **Where should the test run?** On this machine and in CI (recommended when
   the service starts here), in a Kubernetes cluster through Speedscale cloud,
   or both. Show what each needs.
2. **Which recording?** A snapshot ID, a recording directory, or a new one.
3. **For a new one, what may it be recorded against?** Throwaway backends you
   start, or a named test environment. Never production.
4. **May the recorded requests change data there?** Default: no, except in
   throwaway backends.

**Local, also:**

5. **How does it start?** Only if the repository does not say.
6. **Add a CI job?** Name the system you found.

**Cluster, also:**

7. **Which cluster?** List the registered ones. If none is, ask who can
   install the operator.
8. **Which namespace?** Recommend a new one that holds only this service. The
   operator restarts the workload during a replay, so never use one that
   serves people.
9. **How does the build under test get there?** The image, the registry, and
   the command or pipeline that deploys it.
10. **May this traffic be stored in Speedscale cloud?** Recorded requests and
    responses are uploaded. If it holds personal data or credentials, ask
    which data-masking rule to use. If the answer is no, use the local path.

**Both:** build the local one first. It is quicker to fix, and what you learn
about the mocks carries over. Record in the cluster for the cluster test, as
the two reach their backends by different names.

## 3. Build it

First show a table: dependency, protocol, needed at startup or per request,
how it will be recorded and mocked. Mark anything that cannot be, and say
whether to switch it off, leave it out, or stop.

Then follow [references/local.md](references/local.md) or
[references/cluster.md](references/cluster.md). Either way, the recording
needs:

- 10 to 20 requests: the main read paths, a write or two if allowed, and at
  least one bad-input, one not-found and one unauthorized request;
- fixed, old dates, and enough data that no successful answer is empty;
- different inputs to the same endpoint, with different answers;
- a call to every dependency in the table, including the startup ones.

Check it for real credentials and personal data before it goes into a
repository or the cloud.

**SQL backends.** Mocks ignore bound values by default, so a query for the
wrong row still gets an answer, and the match rate still reads 100%. Save this
as `sql-keys.json` in the workspace's `blueprints/` directory:

```json
{
  "id": "sql-keys",
  "name": "Answer each query with the recording made for its own bound values",
  "active": true,
  "tokenizeConfig": {
    "responder": [
      { "extractor": { "type": "sql_query" }, "transforms": [{ "type": "sql_key_params" }] }
    ]
  }
}
```

Fix one thing per run. A call with no recorded answer goes to
[improve-mock-match-rate](../improve-mock-match-rate/SKILL.md), or is recorded
again if it never was. For a response that differs, find out why first: time,
random IDs and ordering can be excused, by exact field name. Anything else may
be a real bug, so show it to the user.

## 4. Prove it

Do all five on the path you built, and keep the output. If a check does not
fail when it should, fix the gate, not the check.

1. **Repeatable.** Ten passes in a row locally, five in a cluster, with the
   real backends stopped or absent.
2. **Catches a changed response.** Change one ordinary field (not an ID or a
   time) on an endpoint recorded with several inputs. The test must fail. Put
   the code back.
3. **Catches a missing mock.** In a copy of the recording, remove every answer
   to one backend call a request depends on. The test must fail.
4. **Catches a dead service.** Make it fail to start. The test must fail
   within its own time limit, not pass or hang.
5. **Nothing gets out.** Show that the service cannot reach a real system. The
   mocks cannot show this: they only see the calls that reach them. Each
   reference says how.

## Rules

- Never record against production. Ask before using a shared environment, a
  namespace you did not create, or a kube context the user did not name.
- Give the service made-up credentials only.
- Never edit recorded files, loosen an assertion, ignore a field or drop a
  request just to get a pass.
- Do not change the service's source code, apart from the temporary change in
  check 2. If it cannot be tested without one, show the smallest change and
  stop.
- Never commit, push or open a merge request unless asked. Name a secret the
  user has to add; never write one down.
- Stop and delete only what you started.

## Result

Above the block, list what was not tested and why, and each ignored field with
its reason. Do not call it isolated unless all five checks passed. End with
exactly this block:

```
### Result
- **Ran:** what ran, against what
- **Outcome:** pass, fail, or the headline number
- **Numbers:** the 2 to 4 metrics that matter for this skill
- **Artifacts:** paths the run wrote
- **Next:** one suggested next step, naming the skill or giving a prompt
```

For this skill: **Ran** is the service, the path (local, cluster or both) and
the recording. **Outcome** is `isolated and passing`, or the check or step
that stopped it. **Numbers** are the proof checks passed of five, endpoints
tested of the total, and dependencies mocked of the total. **Artifacts** are
the files added, the one command that runs the test, and for a cluster the
snapshot ID and report link. **Next** is the other path,
[continuous-validation](../continuous-validation/SKILL.md) to run it on a
schedule, or the skill that fixes what stopped it.
