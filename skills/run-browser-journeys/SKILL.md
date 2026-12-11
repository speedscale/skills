---
name: run-browser-journeys
description: Run a web app's Playwright journeys (end-to-end browser tests) against its frontend with one command, on this machine or in a Kubernetes cluster, and report each journey's result. The frontend's API calls go to the real backend by default, so nothing has to be recorded first, and with capture on the run records the services the journeys reach; a recording can answer the calls instead. Use when users ask to run their journeys, E2E tests or Playwright tests against a frontend, a staging environment or a cluster service, or to drive real traffic through an app while Speedscale captures it.
argument-hint: --url <frontend-url> [<journeys-dir>] [--cluster -n <namespace>] [--mock-from <recording>]
---

# Run Browser Journeys

`proxymock journeys run` runs a directory of plain `@playwright/test` specs
("journeys") against a frontend, waits for them, prints each journey's result
and exits non-zero when one fails. It is the whole task: do not write a runner,
a wrapper around Playwright or a custom reporter.

To build a regression or performance gate from the journeys, or to write
journeys for an app that has none, use
[browser-journey-tests](../browser-journey-tests/SKILL.md) instead.

**Requires** a proxymock build whose `proxymock journeys run --help` exists.
A run on this machine also needs node and `@playwright/test` with Chromium
installed (`npx playwright install chromium`) in or above the journeys
directory, or in `SPEEDSCALE_PLAYWRIGHT_DIR`. A cluster run needs neither: the
journeys run in the generator image.

## 1. Find the journeys and the frontend

- **Journeys:** the directory holding the spec files, with its
  `playwright.config.*` if there is one. The default is `proxymock/journeys`.
  Look for `*.spec.ts` under `e2e/`, `tests/` or `playwright/` when the user
  does not say.
- **Frontend URL:** where the journeys open the app.
  - On this machine: the running dev server or a hosted test environment,
    such as `http://localhost:5173` or `https://staging.example.com`.
  - In a cluster: the frontend as the cluster reaches it, a Service address
    such as `http://frontend.shop:80`, never `localhost`. Find it with the
    `cluster` tool's `services` action (or `kubectl get svc -n <namespace>`).
- **Backend:** the journeys' clicks reach the real backend. Run journeys that
  create, edit or delete only against a backend the user said is safe to test
  against. When in doubt, ask once.

## 2. Run them

| Where | Command |
| --- | --- |
| This machine | `proxymock journeys run <journeys> --url <frontend-url>` |
| A cluster | `proxymock journeys run <journeys> --url <service-url> --cluster -n <namespace>` (add `--kube-context <ctx>`) |
| Calls answered from a recording | add `--mock-from <recording>` to either |

Through MCP, it is the `browser_journeys` tool with `action=run`, `url`,
`journeys-directory`, and `cluster`, `namespace`, `kube-context` and
`mock-from` as needed.

Sign-in, roles and storage state come from a test config: pass
`--test-config <name>` (MCP `test-config`). Never put credentials on the
command line. The run settings (`--browser-retries`, `--browser-video`,
`--browser-viewport`, `--browser-devices`, `--browser-a11y` and the other
`--browser-*` flags `proxymock journeys run --help` lists) work as in a replay.
For a browser proxy, blocked third-party hosts, parallel workers, a self-signed
certificate or a locator-recovery model, use `proxymock replay --browser`
directly.

A cluster run needs a cluster-wide Speedscale install (the TrafficReplay
operator). On a namespaced install, use
[run-snapshot-replay](../run-snapshot-replay/SKILL.md) instead.

With `--mock-from`, the run is an isolation test: a call the recording cannot
answer fails its journey and is listed as `not in the recording:`. A missing
call means the recording does not cover that journey; make one with
[browser-isolation-test](../browser-isolation-test/SKILL.md).

## 3. Read the result

Each journey prints with its file and line: a pass, or a failure with its first
error line. Then the totals. The exit code is 1 when a journey failed.

- **On this machine:** the replay output directory under
  `proxymock/results/` holds `browser-journey-results.json`, the failure
  bundles, and the path to Playwright's traces and screenshots.
- **In a cluster:** failed journeys' screenshots and traces are saved under
  `./browser-artifacts/<report-id>/`, with the `npx playwright show-trace`
  command for the trace. The report stays in the cluster.

A failed `expect` is a possible regression: report it with the journey, the
error and the trace path. When a locator no longer finds its element because
the page changed on purpose, `proxymock journeys heal` proposes a fix (see
[browser-journey-tests](../browser-journey-tests/SKILL.md)).

If a cluster run is refused with "the Speedscale operator in this cluster is
too old to run browser journeys with no recording", the operator needs an
upgrade; [install-speedscale](../install-speedscale/SKILL.md) covers it.

## Result

Report which journeys passed and failed, where they ran, whether the API calls
went to the real backend or a recording, and the trace path of each failure.
