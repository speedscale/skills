---
name: test-plan
description: Turn a PRD, a ticket or a change in the code into a test plan of requirements and the requests that test them, check the plan against the recorded traffic and the API spec, close each gap by recording or generating the missing requests (bad-input and auth requests come from proxymock variations), then replay with the plan to report whether every requirement was met. Use when users ask to test a feature against its spec or PRD, test that bad input and missing or wrong credentials are refused, make sure a change does what the ticket says, write a test plan, check requirement coverage, or find which requirements have no test. For a regression gate on recorded traffic alone, use proxymock-regression-test.
argument-hint: <prd-or-ticket> [--in <recording-dir>] [--spec <openapi>] [--target <url>]
---

# Test plan

A recording shows what the service did. A PRD or a ticket says what it should
do. A test plan joins them: each requirement in the user's words, with the
requests that prove it. proxymock then says which requirements the recorded
traffic already exercises, which it contradicts, and which nothing sends yet.

Terms (RRPair, inbound, HIT/MISS, verdict) are defined in
[`quality-loop`](../quality-loop/SKILL.md#terms-used-the-same-way-in-every-skill).

## 0. Ask once

Unless the user already said:

1. **Source.** The PRD, ticket or document the requirements come from. Without
   one, read the change (`git diff` against the main branch) and the code it
   touches, and say that the plan is inferred from code.
2. **Target.** Where the service runs for the replay (a local port, a hosted
   test environment). Never production unless the user names it.
3. **Recording.** An existing `proxymock/recorded-*` directory or snapshot, or
   none yet.

## 1. Write the plan

Start from `proxymock plan init <name>`, which writes
`proxymock/plans/<name>.yaml`. Replace the example with the real requirements:

```yaml
name: checkout
source: PRD "Checkout v2", docs/prd/checkout.md
requirements:
  - id: R1
    text: A shopper sees the price of an item, tax included.
    source: PRD 2.1
    cases:
      - id: R1.1
        category: functional
        request: GET /price?item={sku}
        expect: {status: 200}
      - id: R1.2
        category: negative
        request: GET /price?item=does-not-exist
        expect: {status: 404}
```

- **One requirement per thing the source says the service must do**, in the
  source's words, with `source` pointing at the passage. Do not invent
  requirements the source does not state. Note them to the user instead.
- **Cases are requests and statuses.** A path segment written `{name}` or `*`
  matches any one segment. `expect.status` is a status (`201`) or a class
  (`4xx`).
- **Cover the edges the source implies.** For each requirement, add a
  `negative` case (bad input, missing resource) and an `auth` case (no or
  another user's credential) when the endpoint is protected. Categories:
  `functional`, `contract`, `negative`, `auth`, `journey`, `load`.
- **What a case cannot express** (a field value, an ordering, a side effect)
  goes in `notes`, and you check it yourself after the replay from the
  replayed pairs. Say which requirements those are.

Show the plan to the user before going on. It is their requirements, read by
you.

## 2. Check it against the workspace

```bash
proxymock plan check --plan <name> --in <recording-dir> [--spec <openapi>]
```

or the `test_plan` MCP tool. Each case comes back:

| State | Meaning | Close it |
| --- | --- | --- |
| `covered` | the recording has the request with the expected status | nothing |
| `contradicted` | the recording has this exact request (no `{name}` in it), never with that status | if the requirement is new, it is the change under test: record again after the change; if not, ask the user whether the status in the plan is right |
| `spec-only` | the spec documents it | `proxymock generate --spec <openapi> --direction inbound`, then send the request through `proxymock record` |
| `uncovered` | nothing sends it, or a templated request was only recorded with other statuses | send the request to the running service through `proxymock record` (the record-traffic skill) |

**Negative and auth cases first, from the recording.** Before writing those
requests by hand, let proxymock make them from the real ones:

```bash
proxymock variations --in <recording-dir> [--spec <openapi>]
```

It writes `proxymock/variations/`: per endpoint, the request with no
credential, with another recorded user's credential on a resource with an id
in the path, with a body field of the wrong type, and with a spec, without a
required field, outside a length or range, or off an enum. Each records the
refusal it should get, so `plan check --in <recording-dir>,proxymock/variations`
counts it toward the plan's `negative` and `auth` cases.

Record new requests into the same recording, so tests and the mocks they
need land together. A case that needs data the service does not have yet (an
order to cancel) needs the request that creates it recorded first.

Run the check again until every case is `covered`, or the user accepts the
gaps. `--fail-on-gaps` makes it a pipeline gate.

## 3. Replay with the plan

```bash
proxymock replay --in <recording-dir> --test-against <target> --plan <name> --test-config regression
```

or `replay_traffic` with `plan`. Replay the variations as their own run,
without a test config, whose status assertions would compare with the
recorded status exactly:

```bash
proxymock replay --in proxymock/variations --test-against <target> --plan <name> \
  --fail-if 'requests.response-match-pct < 100'
```

A variation passes on any 4xx. It fails when the service accepts it, answers
it with a 5xx, or refuses it only after calling a dependency to write, which
needs `proxymock mock` running so its calls are recorded. The run writes `plan-result.json` and a
**Requirements** section in `replay-summary.md`: each requirement `passed`
(every case's requests answered as recorded), `failed`, or `not-run` (some
case had no replayed request). Failure bundles in `replay-failures/` name the
requirement each failed request breaks; read them with
[`analyze-replay-report`](../analyze-replay-report/SKILL.md).

A requirement is judged on recorded evidence. A case recorded from the old
behavior fails after a change that meets a new requirement. That is the
recording needing an update, not the service failing: record it again and
replay.

## Report

```
### Result
- **Ran:** the plan, the recording and the target
- **Outcome:** requirements met, failed and not exercised
- **Numbers:** cases covered before and after closing gaps; failed requests
- **Artifacts:** the plan file, plan-result.json, replay-summary.md
- **Next:** the first failed requirement and the skill for it, or the gaps left
```

List each failed requirement with its cause from the failure bundle, and each
`notes` check you made by hand. Ask before changing the service's code.
