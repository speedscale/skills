---
name: browser-journey-tests
description: Find a web app's existing Playwright tests, or build a basic set from the app's routes, port them to Speedscale's browser runner, and turn the same journeys into both a regression gate (every journey passes, against mocks or the real backend) and a performance gate (web-vitals budgets and a release-over-release comparison of LCP, INP and time to interactive, plus an API load test from a backend recording made while the journeys run). Runs them on this machine against a local dev server, against a hosted test environment such as staging, or inside a Kubernetes cluster. Use when users ask to regression-test or performance-test a frontend, dashboard or web UI, to compare page rendering speed with the previous release, to reuse their Playwright suite with Speedscale or proxymock, to write browser tests for an app that has none, or to run browser journeys in staging, a cluster pod, or locally.
argument-hint: <repo-dir> [--target <frontend-url>]... [--build | --port] [--regression | --performance | --both]
---

# Browser Journey Tests

One directory of plain `@playwright/test` specs ("journeys") feeds two gates:

- **Regression:** every journey passes, gated on `browserJourneyPassPct`, with
  the frontend's API calls answered from a recording (hermetic) or sent to the
  real backend (observed).
- **Performance:** web-vitals budgets on the same journeys (Tier A), and an API
  load test from the backend traffic the journeys generate (Tier B).

Speedscale's browser runner executes and scores them. Do not write a runner,
a wrapper around Playwright, or a custom reporter. Terms (HIT/MISS, verdict,
exit code) are defined in
[quality-loop](../quality-loop/SKILL.md#terms-used-the-same-way-in-every-skill).

**Requires** a proxymock build whose `proxymock replay --help` lists
`--browser`, plus node and `@playwright/test` with Chromium installed
(`npx playwright install chromium`) in or above the journeys directory.
`scripts/find-playwright.sh` checks the first two.

## 0. Ask once, then do not ask again

Unless the user already said:

1. **Targets.** Which of these the journeys must run against, with URLs: a
   local dev server, a hosted test environment (staging, QA, preview), a
   cluster (the journeys run in the generator pod). Production only if the user
   names it, and then read-only journeys only.
2. **Writes.** Which targets are safe for journeys that create, edit or delete.
   Default: none.
3. **Identity.** Which test accounts the journeys sign in as (one, or one per
   role such as admin and viewer, or one per parallel worker when journeys
   would collide on a shared account), and where their credentials live.
   Never use the user's own account or browser cookies.

## 1. Find what exists

```bash
scripts/find-playwright.sh <repo-dir>
```

It lists `@playwright/test` versions, configs, spec directories and the
portability findings: settings in `playwright.config.*` the runner overrides,
absolute URLs, `process.env`, package and out-of-directory imports, uploads,
serial tests, fixed waits, `test.only`. Read the specs it lists and the app's
router and navigation before deciding.

- **Specs exist:** port the ones that cover real user flows (step 2a). Leave
  measurement or fully stubbed specs (every API call answered by `page.route`)
  where they are; they test something else.
- **None exist,** or the user asked for a fresh set: build them (step 2b).
- **Cypress, WebdriverIO or other frameworks:** port only the flows the user
  picks. Do not convert a whole suite unasked.

## 2. Write the journeys directory

Put journeys in a new directory with `read-only/` and, if writes were allowed,
`writes/` (for example `e2e/journeys/read-only/`), following the repo's layout.
Copy and adapt existing specs rather than editing the team's suite in place,
unless that suite already meets the checklist. Read
[references/porting-checklist.md](references/porting-checklist.md) before
writing a line: it covers what the runner sets, what ships to a cluster,
sign-in, enforcing read-only, and selectors.

**2a. Port.** Apply the checklist file by file. Keep a `playwright.config.ts`
at the journeys root for projects, retries and `use` options; move each env
var into a constant, the storage state, or `generator.browser.env`.

**2b. Build.** Derive journeys from the app, not from imagination:

- One journey per user-visible capability: each top-level route renders its
  main content; list to detail; search or filter changes the result; key forms
  validate. Start with 5 to 10, not 50.
- The first journey is the **auth canary** (it asserts the expected test
  identity), so a broken sign-in shows as one red line.
- Wrap meaningful actions in `test.step('open order', ...)`. Steps appear in
  the report, and each captured request is credited to its step.
- Assert an outcome the user would see (a row, a heading, a total), never only
  that navigation finished.
- When the user has a recording of real users (of the browser, or of the
  backend), let proxymock find the clicks for you:
  `proxymock journeys explore --in <recording> --url <frontend-url>`. It follows
  one recorded user's API calls in order, finds the link, button or form fill
  that makes each one with the API answered from the recording, and writes a
  spec whose steps wait for those calls. `--list` shows the sessions, `--session`
  picks one, `--api-host` names the host the frontend calls when the recording
  names another. It prints the calls no action made; write those steps by hand.
  Secret fields are read from `JOURNEY_<FIELD>` variables, never written down.
- When the user can say what a journey does but has no matching session,
  `proxymock journeys create "<what it does>" --in <recording> --url
  <frontend-url> --model <model>` (with `--model-endpoint` for a local server
  such as Ollama) has the model use the frontend with the API answered from the
  recording and writes the spec only if it passes a replay against the
  recording. The page's accessibility tree goes to the model; ask which model
  the user allows. Secrets come from `JOURNEY_*` variables. For a screen the
  recording never reached, `--live` (instead of `--in`) has the model use the
  live backend, records its calls, and keeps the spec only if it replays
  clean against that new recording; calls that may change data are blocked
  unless `--allow-writes`. Pass the app's third-party hosts (tag managers, ad
  pixels, analytics) as `--block` patterns, or their beacons count as writes.
  Use it only after the user confirms the backend is a test environment.
- When there is no recording yet and the user wants to know what to test,
  `proxymock journeys discover --url <frontend-url> --model <model>` follows
  the frontend's links (no button clicks), records the live API calls on the
  way and writes a test plan to `proxymock/journey-plan.md`. `--sign-in "<goal>"`
  signs in first. `--author` also writes each planned journey by clicking
  through the live backend, with calls that may change data blocked, and
  `--allow-writes` adds the ones that change data: use them only after the
  user confirms the backend is a test environment.
- A person can record a journey with `proxymock record --browser <url>`
  (Playwright codegen in a window; close it to stop). An agent cannot click
  through codegen: explore from a recording, or write the spec from the code.

**Stability check.** Run the directory three times in a row (step 4's command
works, or plain `npx playwright test <dir>` with a throwaway config that sets
`baseURL`). A journey that fails even once is fixed or removed before it joins
a gate. Run it with `--browser-retries 0` so a retry cannot hide flake.

**Flaky journeys already in a gate.** `proxymock journeys history` (MCP
`browser_journeys` action=history) gives each journey's flake rate and marks
the flaky ones: passed only on a retry, or broke and recovered at least twice.
Fix a flaky journey when you can. When it cannot be fixed now, and only with
the user's agreement, quarantine it with a reason such as a ticket:
`proxymock journeys quarantine add "<title>" --file <spec> --reason "<why>"`
(action=quarantine). It still runs and is reported, but cannot fail a replay,
its goals or CI. The list is the workspace's `browser-quarantine.json`; commit
it so CI uses it. In Speedscale cloud the tenant's list, kept on a report's
Journeys tab, applies to every browser replay. Check a fix with
`--browser-no-quarantine`, then `proxymock journeys quarantine release
"<title>"`.

## 3. Make a recording

Journeys that only drive the real backend need no recording:
[run-browser-journeys](../run-browser-journeys/SKILL.md) runs them with
`proxymock journeys run`. A hermetic run answers the API calls from a
recording. Pick one:

- **Headless, agent-run:** `proxymock journeys record --browser <journeys>
  --url <frontend-url> --out proxymock/recorded-<name>` runs the journeys once
  against the live app through a recorder and keeps only the API calls, with
  the browser's clock and randomness pinned so a replay asks for the same
  calls. It also copies the journeys into the recording and writes an
  isolation test config; [browser-isolation-test](../browser-isolation-test/SKILL.md)
  covers that use. Add `--no-verify` when you only want the recording.
- **A person at the keyboard:** `proxymock record --browser <frontend-url>`;
  it also writes a starter spec under `<out>/journeys/`.
- **A DevTools HAR:** `proxymock import har session.har --mocks-only --out proxymock/recorded-<name>`.

Then summarize it ([proxymock-summarize-recording](../proxymock-summarize-recording/SKILL.md))
and confirm the API hosts the journeys call are there.

**An API on the frontend's own origin is mocked too.** The runner loads the
frontend's pages and scripts directly and sends the page's fetch and XHR calls
to that origin (a dev-server `/api` proxy) to the proxy, so nothing needs to move
to another port. Server-sent event streams are not routed and reach the real
backend through the frontend.

## 4. Regression gate

```bash
proxymock test-config new <name>-regression --from standard
jq '.rules = [{"metricName":"browserJourneyPassPct","type":"TOO_LOW","value":100,"action":"ALERT"}]' \
  proxymock/testconfigs/<name>-regression.json > proxymock/testconfigs/<name>-regression.json.tmp \
  && mv proxymock/testconfigs/<name>-regression.json.tmp proxymock/testconfigs/<name>-regression.json
proxymock test-config compile <name>-regression >/dev/null
```

Put sign-in (`generator.browser.storageState`, `generator.browser.tokens`,
`generator.browser.roles`, `generator.browser.env`) and
`generator.browser.journeyTimeout` in this config, never on a command line.
A config holding a resolved secret is not committed; one holding only
`${{secret:...}}` references can be.

**Hermetic** (API answered from the recording):

```bash
proxymock mock --in proxymock/recorded-<name>          # background; forward proxy on 4140
proxymock replay --in proxymock/recorded-<name> --browser <journeys>/read-only \
  --test-against <frontend-url> --test-config <name>-regression \
  --browser-proxy http://localhost:4140 --browser-ignore-https-errors \
  --browser-block '<analytics-glob>'
```

**Observed** (real backend, answers compared with the recording): the same
`replay`, with the mock server started as
`proxymock mock --in proxymock/recorded-<name> --observe-real-apis`. Every call
then goes to the real API, and one that answers differently from the recording
is named on the step that made it. Dropping `--browser-proxy` also reaches the
real API, but nothing is compared.

Read the output: `✓`/`✗` per journey with file and line, `not in the recording:`
(a mock miss: hand off to [improve-mock-match-rate](../improve-mock-match-rate/SKILL.md)),
`answered differently from the recording:`, the pass count, p95 vitals, and the
path to traces of failed journeys. `browser-journey-results.json` in the out
directory has the same data, and `proxymock web` shows it.

Then read the `TEST CONFIG GOALS` block. Each browser goal must say `PASS` or
`FAIL`. `NOT EVALUATED ... no source for the metric` means this proxymock
build does not evaluate browser goals locally (cluster and cloud replays always
do). A failed journey still fails the run there, through the implicit
`failedVUsers <= 0` goal, but a web-vitals budget never can. Upgrade proxymock
before relying on step 5 locally, and say so in the result.

**Prove the gate can fail.** Add a throwaway journey that cannot pass
(`await expect(page).toHaveTitle('not-this-app')`), run, confirm exit code 1
and the missed goal, then delete it. Do the same once with the auth canary by
running without storage state: it must fail on its own line.

**When a journey fails on a locator** because the page changed on purpose,
run `proxymock journeys heal --in <recording> --browser <dir> --url <frontend-url>`
(the failure bundle's next step names the exact command). It tries the elements
that most resemble the lost one and accepts a replacement only when the journey
passes and makes the same API calls, for the same products and quantities, as
the newest replay where it passed, read from `--baseline` (default the
workspace's results). It writes
`journey-heal.diff` beside the journeys directory, with paths from the git
repository's root (heal prints where to apply it from); show the user the diff,
and apply it with `git apply` or `--write` only when they agree. When the user
wants the fix reviewed as a pull request, `--pr` commits it to
`proxymock/heal/<base>` through the GitHub or GitLab API and opens or updates
one into the base branch; ask before using it, since it publishes. It never
changes an assertion: a failed `expect` is a possible regression, so report it
instead.

**To keep a run going through a renamed element**, `--browser-recover-model
<model>` (with `--browser-recover-endpoint` for a local server such as Ollama)
asks a model for a replacement when a locator finds nothing; in a cluster or
cloud replay `--browser-recover` uses the tenant's model. A recovered journey
passes only if all its calls were answered from the recording and any product
or quantity it then sent is confirmed: by the newest passing run in the
workspace's results, or by a `speedscale:protect` annotation such as
`productId=kube-hoodie`. Never copy the value from the failure into the
annotation; ask the user what the journey should buy. The output's
`journey-recover.diff` holds the new locators. The page's accessibility tree
goes to the model, so use one the user approved for their app. Recovery is a
stopgap: show the user the patch and get the journeys fixed.

**Annotations a journey can carry**, as Playwright's own
`{ annotation: [{ type, description }] }` test option:
`speedscale:protect` names a request field a repair must not change (`color`),
or the value it must have (`productId=kube-hoodie`); `speedscale:require` names
a call every run must make (`POST /orders`, with `*` for one path segment);
`speedscale:dismiss` is the selector of a known banner's button
(`role=button[name="Accept all"]`), clicked whenever it blocks an action.

**When a journey fails on a screenshot comparison**, the replay output lists it
in `screenshot-review.json` with the expected, actual and diff images under
`browser-artifacts/`. Show the user the images (`proxymock journeys screenshots
<replay-dir>` prints their paths) and let them decide: `proxymock journeys
screenshots accept <replay-dir>` makes the new image the baseline, `reject
--reason` records a change to fix and keeps the journey failing, and `accept
--pr` proposes the baselines as a pull request (ask first, since it publishes).
Never accept a screenshot on your own to make a run pass.

## 5. Performance gate

Read [references/performance.md](references/performance.md). In short:

- **Tier A (always):** in `<name>-perf`, gate each release against the
  previous one with `TOO_HIGH_VS_BASELINE 10` (percent) on `browserLcpP95`,
  `browserInpP95` and `browserTtiP95`, keep absolute ceilings as a second
  guard (LCP 2500, INP 200, CLS 0.1), and `browserJourneyPassPct TOO_LOW 100`
  alongside. INP, TTI and TBT need Chromium; INP also needs a journey that
  interacts. Measure a production build or hosted environment for absolute
  numbers; a dev server is only good for comparing builds. Prove one budget
  can fail, and show the change with `proxymock report --baseline <run>` or
  proxymock web's compare view.
- **Tier B (when the backend can be recorded):** record the backend's inbound
  traffic while the journeys run, then load it with
  [proxymock-load-test](../proxymock-load-test/SKILL.md) or, for a cluster
  workload, [run-snapshot-replay](../run-snapshot-replay/SKILL.md) in load mode.
  The browser run's own captured traffic is outbound and cannot be the load
  workload. If the backend cannot be recorded, Tier B is **untested**, said so.

## 6. Run it on each target

| Target | Command |
| --- | --- |
| Any target, journeys only, real backend | `proxymock journeys run <journeys>/read-only --url <frontend-url>` (add `--cluster -n <namespace>` for a cluster); see [run-browser-journeys](../run-browser-journeys/SKILL.md) |
| Local dev server | step 4's command, `--test-against http://localhost:<port>` |
| Hosted test environment | the same, `--test-against https://<staging-host>`, read-only journeys unless writes were allowed |
| In a cluster (generator pod) | `proxymock cluster replay start --in proxymock/recorded-<name> --browser <journeys>/read-only --target <frontend-url> --test-config <name>-regression --wait` (add `--no-mocks` for the real backend) |
| In a registered cluster through Speedscale cloud | `proxymock cloud replay --in proxymock/recorded-<name> --browser <journeys>/read-only --cluster <cluster> -n <namespace> --target <frontend-url> --test-config <name>-regression --wait` |
| Scheduled in Speedscale cloud | `proxymock cloud push snapshot --in proxymock/recorded-<name> --browser <journeys>/read-only`, then schedule a replay of that snapshot with the test config |
| CI on each pull request | `proxymock ci init github --browser <journeys>/read-only --app-command <start the frontend> --app-port <port>` (or `gitlab`), which writes the proxymock Action or component with `browser` set |

Through the MCP tools, `browser_journeys` `action=run` runs the journeys alone,
and the same runs are `replay_traffic` with `browser`
(locally), the `cluster` tool's `replay-start` with `browser` and `target`, and
`cloud_replay` `start` with `browser` and `target`. Each takes the run settings
(`browser-retries` on `replay_traffic`, `browser_retries` on the others, and so
on) instead of the `--browser-*` flags.

For the cluster and cloud, hand the mechanics (context, namespace, snapshot
source, waiting, reading the report) to
[run-snapshot-replay](../run-snapshot-replay/SKILL.md). Cluster specifics:

- The URL must be reachable **from the pod**: a public hosted environment or an
  in-cluster service URL, never `localhost`.
- Only the journeys directory ships, with no `node_modules`. The checklist's
  import rule is what makes it run there.
- Secrets referenced as `${{secret:<name>/<key>}}` must exist as Kubernetes
  secrets in the replay's namespace.
- Failed journeys' traces and screenshots come back with the report, or, for a
  cloud-free run, under `./browser-artifacts/<report-id>/`.
- `--snapshot-source cloud` also compares the real API's answers with the
  recording; a cloud-free run does not.

Wire each target as one script or package task (for example
`journeys:local`, `journeys:staging`, `journeys:cluster`) that runs the exact
command above, so the gate reruns with no agent. A saved gate is done only
after its entry point has run once, unattended, and passed.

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

For this skill: **Ran** is the journeys directory (ported or built, and how
many journeys), the recording, the mode (hermetic or observed) and each target
run. **Outcome** is the regression gate's pass/fail per target and the
performance gate's verdict, naming Tier B as untested when it did not run.
**Numbers** are journeys passed of total, p95 LCP, INP, TTI and TTFB with
their change from the baseline run, and Tier B's p95
latency and rps when it ran. **Artifacts** are the journeys directory, the
recording, both test configs, `browser-journey-results.json`, and the entry
points created. **Next** is the next target to wire, `improve-mock-match-rate`
for mock misses, or `proxymock-perf-container` to judge a Tier B number.
