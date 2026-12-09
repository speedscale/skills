---
name: browser-isolation-test
description: Build an isolation test for a browser-based application, where Playwright drives the real frontend and every backend call is answered from a recording, so the test runs with no backend connected. Starts from the app's existing Playwright suite or writes journeys when there is none, records the backend once while they run, proves the test passes with only the frontend reachable, and leaves one recording (a snapshot) that replays as a full browser test on a laptop, in CI, or in Kubernetes. Use when users ask to test a frontend, web app, SPA or dashboard in isolation, without its backend, against mocked APIs, hermetically, or to make their Playwright tests independent of a staging backend.
argument-hint: <repo-dir> --url <frontend-url> [--journeys <dir>] [--target laptop|cluster|cloud]...
---

# Browser Isolation Test

An **isolation test** of a frontend: Playwright drives the real frontend (a
dev server, a production build, or the deployed image), and every call the
browser makes beyond the frontend's own pages is answered from a recording.
Nothing behind the frontend needs to be running, and nothing the test does
can reach it. The finished test is **one recording** that carries:

- the API calls the journeys made, which answer the replay;
- the journeys themselves, in `<recording>/journeys`;

and a workspace test config, `<name>-isolation`, that starts the browser's
clock at the recording's time, seeds its randomness, and fails any journey
whose calls the recording did not answer. Pushed to Speedscale cloud, the recording and
config become a snapshot the dashboard and a cluster can replay.

Do not write a mock server, a `page.route` stub layer, a wrapper around
Playwright or a custom reporter: proxymock records, mocks and scores. Terms
(HIT/MISS, verdict, exit code) are defined in
[quality-loop](../quality-loop/SKILL.md#terms-used-the-same-way-in-every-skill).

**Requires** a proxymock build whose `proxymock journeys record --help` exists,
plus node and `@playwright/test` with Chromium installed
(`npx playwright install chromium`) in or above the journeys directory. Check
both with
[find-playwright.sh](../browser-journey-tests/scripts/find-playwright.sh).
A cluster replay needs a Speedscale operator release that has the same
isolation support; check with the user before promising one.

## 0. Ask once, then do not ask again

Unless the user already said:

1. **Frontend.** How to start it locally and its URL (for example
   `npm run dev` on `http://localhost:5173`), and for a cluster, its image or
   deployment and its in-cluster URL.
2. **Backend to record against.** One the user says is safe to test against,
   such as a local stack or staging, never production. Say that the
   recording run's calls reach it for real.
3. **Writes.** Whether journeys may create, edit or delete there. Default: no.
4. **Identity.** The test account the journeys sign in as, and where its
   credentials live. Never the user's own account or browser cookies.
5. **Where it must replay.** A laptop, CI, a Kubernetes namespace (with or
   without Speedscale cloud), or all three.
6. **Model.** Which model may write journeys (`journeys discover` and
   `journeys create`), such as a Bedrock model or a local one through
   Ollama. Each page's accessibility tree goes to it; secrets never do. With
   none approved, write the journeys by hand.
7. **API contract.** Where the API's OpenAPI spec, `.proto` or GraphQL
   schema lives, so coverage can be measured (step 5).

## 1. Find what exists

Run browser-journey-tests'
[find-playwright.sh](../browser-journey-tests/scripts/find-playwright.sh)
on `<repo-dir>`. It lists `@playwright/test` versions, configs, spec directories and
portability findings. Then read the specs it lists and the app's router.

- **Specs that drive real user flows exist:** port them (step 2a).
- **Specs that answer every call themselves** (`page.route` on every API, a
  stub gateway, MSW): leave them alone. They are already isolated, against
  hand-written answers; this test answers from real ones.
- **No specs, or only those stubbed ones:** write journeys (step 2b).
- **Cypress or another framework:** port only the flows the user picks.

## 2. Write the journeys directory

Make a new directory, such as `e2e/isolation/`, with a `playwright.config.ts`
at its root. Copy and adapt specs rather than editing the team's suite.
Before writing a line, read both checklists:

- [porting-checklist.md](../browser-journey-tests/references/porting-checklist.md):
  what the runner sets, what ships to a cluster, imports, sign-in.
- [isolation-checklist.md](references/isolation-checklist.md): what makes a
  journey repeatable against a recording. The short version: the journey's
  own data is fixed, never random or dated; it asserts through the page,
  never by calling the backend itself; and it needs no same-origin event
  stream or WebSocket.

**2a. Port.** Apply both checklists file by file. Turn each `process.env`
read into a constant or a `generator.browser.env` entry, and each
backend fixture (seed data made through the API) into data the recording
already has.

**2b. Write.** One journey per user-visible capability, 5 to 10 to start:
each top-level route renders its main content, list to detail, search or
filter, and key forms. The first journey is the **auth canary**: it asserts
the signed-in identity. Wrap actions in `test.step(...)` and assert what a
user would see.

With a model approved (question 6), have it write them against the live
backend, which records the calls each journey makes and keeps a journey only
if it then replays clean against that recording. First load the app once and
list its third-party hosts (the isolation checklist's "Third-party scripts"),
and pass each as a `--block` pattern: an ad pixel's beacon is a POST, so
unblocked it fails the write gate below and lands in the recording.

```bash
proxymock journeys discover --url <frontend-url> --model <model> --author \
  --storage-state <signed-in state> --max-pages 50 --max-journeys 15 \
  --block '**/www.googletagmanager.com/**' --block '**/*.linkedin.com/**'
```

It follows links only to map the app, writes a plan to
`proxymock/journey-plan.md`, and writes each planned journey into
`proxymock/journeys`. For a capability the plan missed, or a screen behind a
click the crawl could not follow:

```bash
proxymock journeys create "<what the user does>" --url <frontend-url> --model <model> --live \
  --block '**/www.googletagmanager.com/**' --block '**/*.linkedin.com/**'
```

Both block every call that may change data unless the user agreed to writes
(question 3); only then add `--allow-writes`. A journey that needs a write is
reported, not kept, with the blocked calls named. A blocked call that only
reads but is not named like a read (an RPC such as `ServiceSaturation`)
goes in `--reads` once the contract or the server's code shows it reads. Copy the kept specs into the journeys directory and read
each against the isolation checklist before step 3. A recording of real
users turns into journeys too: `proxymock journeys explore --in <recording>
--url <frontend-url>` (see
[browser-journey-tests step 2b](../browser-journey-tests/SKILL.md#2-write-the-journeys-directory)).

**Stable first.** Run the directory three times against the live app
(`npx playwright test` with a throwaway config that sets `baseURL`, or step
4's command with `--no-verify`). A journey that fails once is fixed or
removed before it is recorded.

## 3. Sign in once, outside the recording

An identity provider's login (OIDC, SAML, PKCE) carries values that change on
every run, so a recording of it never matches again. The journeys must start
signed in instead:

- When the app has a sign-in that needs no identity provider (an API key
  header, a demo or kiosk host, a test-only token), prefer it: nothing about
  it changes between runs. Check that it reaches a tenant or account made for
  testing, and say which one.

- When the app keeps its session in a cookie or `localStorage`, make a
  storage state once against the live app (the team's login setup project,
  or `npx playwright codegen --save-storage`) and put it in a sign-in test
  config: `proxymock test-config new <name>-sign-in --from regression`, then
  `generator.browser.storageState` with `${{secret:...}}` references for the
  session values. The app's own "who am I" calls are then recorded like any
  other and answered in every replay; the mocks never check a token.
- When the app takes a token, mint it with `generator.browser.tokens`.
- A login setup project can stay only if its requests go to the app's own
  backend, not an identity provider. Otherwise drop the dependency.

Check the sign-in with the auth canary before recording.

## 4. Record and prove the isolation test

With the frontend and the backend running:

```bash
proxymock journeys record --browser e2e/isolation --url <frontend-url> \
  --out proxymock/recorded-<name> --from <name>-sign-in
```

(MCP: `browser_journeys` with `action=record`.) It:

1. Runs the journeys once against the live app through a recorder, with the
   browser's clock starting at now and its randomness seeded. The journeys
   must pass; a recording of a failing run is refused. Each journey waits for
   the calls its last steps started, so a detail page's calls are recorded.
2. Keeps only the API calls in `--out`, and copies the journeys into
   `<out>/journeys`.
3. Writes the test config `<out name>-isolation` (or `--test-config`), a copy
   of `--from` with isolation on and two goals: `browserJourneyPassPct` at
   100 and `browserMockMissCount` at 0.
4. Replays the recording as the isolation test, starting its own mock server
   that passes nothing through, and fails if any journey fails or any call
   was not answered from the recording.

When its replay (item 4) fails, read each `✗` journey's `not in the recording:` lines
and fix the cause, then record again with `--force`:

| What the missed call shows | Cause | Fix |
| --- | --- | --- |
| A time more than 5 minutes from the recorded one | Times within 5 minutes already match; a bigger gap comes from a time the app read elsewhere (a server-sent time, a date the journey typed) | Make the journey independent of it, or hand the call to [improve-mock-match-rate](../improve-mock-match-rate/SKILL.md) |
| An ID or name that differs | The journey's own code made it random (`randomUUID()` in the spec runs in Node, which is not seeded), or a response it was built from differs | Use fixed data in the journey |
| `(never reached the mocks)` | A host skipped the proxy, such as one in `proxyBypass` | Remove the bypass, or `--browser-block` the host when the app works without it |
| `(an event stream ...)` or `(a WebSocket ...)` | A same-origin stream, which a recording cannot answer | Serve it from another origin, block it when the journey does not need it, or leave that journey out |
| A call the recording run never made | The journey branches on state (a first-visit banner, a feature flag) | Pin the state in the storage state or the journey |

A journey can also fail with no missed call: a list renders empty, or a
spinner never ends. The answer reached the page but the app rejected it. Open
the failed journey's trace (`npx playwright show-trace`), read the console
errors, and hand the call that errored to
[improve-mock-match-rate](../improve-mock-match-rate/SKILL.md). The same
symptom on the recording run itself, with a pinned clock, means the app needs
its clock to run; `journeys record` runs it unless `--clock-fixed`.

Any other mismatch is a mock-matching problem: hand it to
[improve-mock-match-rate](../improve-mock-match-rate/SKILL.md).

A journey that fails because the UI moved, not because a call changed, is
for `proxymock journeys heal --in proxymock/recorded-<name> --browser
<journeys> --url <frontend-url> --baseline proxymock/results`: it runs with
the passing run's clock and seed, and keeps a new locator only when the
journey then makes the same calls.

**Scan accessibility on the way.** Set
`generator.browser.accessibility.scan` to `true` in
`proxymock/testconfigs/<name>-isolation.json` (and `failImpact` to
`serious` when the user wants violations to fail the test). Every replay then
reports axe-core violations per journey, at no cost in calls.

**Repeat it.** Replay three more times with the backend stopped:

```bash
proxymock replay --in proxymock/recorded-<name> --test-config <name>-isolation
```

It must pass every time with nothing behind the frontend running. Then prove
the gate can fail: replay once with `--browser-random-seed wrong` (the
request IDs change, so a call misses and the run exits 1) and once with a
throwaway journey that cannot pass. Delete the throwaway.

## 5. Measure coverage and widen it

The journeys cover only the API their screens call. Measure how much:

```bash
proxymock coverage --spec <contract> [-I <proto import dir>] --in proxymock/recorded-<name>
```

A browser recording has only outbound calls, so coverage counts those, gRPC-web
included: operations (RPCs or endpoints) reached of the contract's total.
Many operations are not the frontend's (admin or service-to-service APIs);
grep the frontend's source for the client calls it makes to find the ones it
can reach, and report both figures.

For each screen behind an uncovered operation the frontend calls, write a
journey with `proxymock journeys create "<reach that screen>" --live` (step
2b's rules and `--block` patterns apply), add the kept ones to the journeys directory, then record
everything again so all journeys share one recording and one clock:

```bash
proxymock journeys record --browser e2e/isolation --url <frontend-url> \
  --out proxymock/recorded-<name> --from <name>-sign-in --force
```

Measure again and report coverage before and after. Stop when the
remaining uncovered operations are ones the frontend never calls, or need
writes the user did not agree to.

## 6. Replay it everywhere

The recording and its test config are the whole test. Commit both
(`proxymock/recorded-<name>/` and `proxymock/testconfigs/<name>-isolation.json`)
unless the recording holds data the user must not commit; then keep it in
Speedscale cloud only. Add `proxymock/` to the repository's formatter and
linter ignores (`.prettierignore`, `.eslintignore`, `.markdownlintignore`):
a pre-commit hook that rewrites the recording's Markdown or JSON files is
the last thing a recording should go through.

| Where | Command |
| --- | --- |
| Laptop, against the recorded frontend URL | `proxymock replay --in proxymock/recorded-<name> --test-config <name>-isolation` |
| Laptop or CI, against another frontend address | the same, with `--test-against <frontend-url>` |
| Kubernetes, from the kubeconfig | `proxymock cluster replay start --in proxymock/recorded-<name> --test-config <name>-isolation --target <frontend URL inside the cluster> -n <namespace> --wait` |
| Speedscale cloud snapshot | `proxymock cloud push snapshot --in proxymock/recorded-<name>`; it stores the journeys and the workspace test configs with it |
| A registered cluster through Speedscale cloud | `proxymock cloud replay --in proxymock/recorded-<name> --test-config <name>-isolation --cluster <cluster> -n <namespace> --target <frontend URL inside the cluster> --wait`, or the dashboard's replay launcher with the snapshot, the **Browser journeys** start and the `<name>-isolation` config |

In a cluster:

- **The frontend must already run there.** Deploy its own image (a
  production build) in the namespace. Its configured API addresses do not
  matter: the browser's calls go to a responder beside it, which answers
  every host from the recording and refuses anything else.
- **The target is the frontend's in-cluster URL**, such as
  `http://web.shop.svc:80`, never `localhost`. Calls the page makes to its
  own origin are sent as if to the frontend the recording was made against,
  so they still match.
- **A server-rendered frontend** (Next.js, Remix, Nuxt) also calls the
  backend from its own server. Record those calls in the same recording:
  start the frontend under `proxymock record --out <dir> -- <start command>`
  and pass `--recorder-url http://localhost:4140 --recorder-dir <dir>` to
  `journeys record`. On a laptop, replay with the frontend started under
  `proxymock mock --in proxymock/recorded-<name> --no-passthrough -- <start command>`.
  A cluster replay cannot yet mock the frontend server's own calls: say so,
  and run that part on a laptop or in CI.
- Hand waiting, reading and reruns to
  [run-snapshot-replay](../run-snapshot-replay/SKILL.md).

Wire each target the user asked for as one package script (for example
`isolation:local`, `isolation:cluster`) that runs the exact command above,
and run each once, unattended, before calling it done. For CI, run
`proxymock ci init github|gitlab --in proxymock/recorded-<name> --browser proxymock/recorded-<name>/journeys --app-command <start the frontend> --app-port <port>`.
It finds `<name>-isolation` and writes `test-config: <name>-isolation` and
`mock: false`: the replay answers the browser's calls from the recording, and
`mock: true` would pass a call the recording misses through to the real
backend. Check both lines in what it wrote. Name another config with
`--test-config`. Commit the recording and the test config together, with no
`storageState` in the config.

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

For this skill: **Ran** is the journeys (ported or written, how many), the
backend they were recorded against, and each target replayed. **Outcome** is
whether the isolation test passed with the backend stopped, per target.
**Numbers** are journeys passed of total, API calls recorded,
`browserMockMissCount` (0 when it passed), and operations covered of the
contract's (and of those the frontend calls), before and after step 5. **Artifacts** are the journeys
directory, the recording, the test config, the snapshot ID if pushed, and the
scripts created. **Next** is the next target to wire, `improve-mock-match-rate`
for a call that will not match, or `browser-journey-tests` to add web-vitals
budgets to the same journeys.
