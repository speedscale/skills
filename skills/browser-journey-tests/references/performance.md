# Performance from browser journeys

The browser runner runs each journey **once** per replay; it has no virtual
users and no duration. Performance therefore has two tiers, and a result
names which tiers ran.

## Tier A: what users feel (always available)

Each journey reports web vitals, and the run reports aggregates that a test
config's `rules` can gate:

| Metric | Meaning |
| --- | --- |
| `browserJourneyPassPct` | Percent of journeys that passed. Gate at `TOO_LOW 100` in every perf config: a fast failure is not a pass. |
| `browserLcpP50` / `browserLcpP95` / `browserLcpMax` | Largest Contentful Paint, ms |
| `browserInpP50` / `browserInpP95` / `browserInpMax` | Interaction to Next Paint, ms: the slowest click, tap or keypress on the journey's last page, from input to the next frame, leaving out one in every 50. Chromium only, and only a journey that interacts reports it. |
| `browserTtiP50` / `browserTtiP95` / `browserTtiMax` | Time to interactive, ms: when the page was first usable, the end of the last long task before 5 seconds without one, never before DOMContentLoaded. Long tasks after the journey's first click or keypress are left out, so the journey's own actions do not move it. Chromium only. |
| `browserTbtP50` / `browserTbtP95` / `browserTbtMax` | Total Blocking Time, ms: main-thread time past 50 ms of each long task between First Contentful Paint and time to interactive. Chromium only. |
| `browserFcpP50` / `browserFcpP95` / `browserFcpMax` | First Contentful Paint, ms |
| `browserTtfbP50` / `browserTtfbP95` / `browserTtfbMax` | Time to First Byte, ms |
| `browserClsP50` / `browserClsP95` / `browserClsMax` | Cumulative Layout Shift (unitless) |

Steps:

1. **Measure where it means something.** A dev server (Vite, webpack-dev-server,
   `next dev`) serves unbundled, unminified code; its vitals are only useful to
   compare two builds on the same machine. For absolute budgets, run against a
   production build (`vite preview`, `next start`, the built container) or a
   hosted test environment. Say which in the result.
2. **Get samples.** One run is one sample per journey. For a stable p95, either
   replay the run 3 to 5 times and compare, or keep a `perf/` journeys
   directory whose specs register the journey several times:

   ```ts
   for (const i of [1, 2, 3, 4, 5]) {
     test(`open orders #${i}`, async ({ page }) => { /* the same journey */ });
   }
   ```

   `--browser-workers N` runs N journeys at once, which adds concurrency
   (useful for "does it degrade with 4 users at once"), but never more than
   the number of journeys. Browser concurrency is not a throughput test; that
   is Tier B.
3. **Gate each release against the previous one.** A `TOO_HIGH_VS_BASELINE`
   goal fails when the metric rose above the baseline by more than `value`
   percent, and by at least 50 ms (0.05 for CLS), so TBT or CLS near 0 does
   not fail on a blip. With no `baselineReportId` the baseline is the previous release:
   the most recent earlier run of the same test config that measured the
   metric (in Speedscale cloud, of the same snapshot, preferring a report of
   another image tag, so a rerun of a release is compared with the release
   before it, while a shared tag like `latest` still finds the previous
   report; locally there is no image tag, so a rerun counts; a cloud-free
   cluster replay compares with the previous one of the same test config in
   the same kubeconfig context, kept as `proxymock/reports/<id>.json` when
   proxymock read its result, so keep that directory between CI runs, and it
   needs Speedscale v2.5.1601 or later in the cluster, or proxymock refuses
   to start it). The
   first run has no baseline and passes; it is the next run's baseline. Set
   `baselineReportId` to pin one: a report id in the cloud, a run directory
   under `proxymock/results` locally, a kept report id for a cluster replay. 10% suits LCP, INP and TTI on a
   production build; on numbers of tens of milliseconds, a few milliseconds
   of noise is a large share, so leave TBT, FCP and TTFB to the ceilings.
4. **Keep absolute ceilings as a second guard.** A release that drifts 9% at
   a time never trips a 10% gate. Read the baseline p95s from the terminal
   summary (`Web vitals (p95 across journeys): ...`) or
   `browser-journey-results.json`, and cap each vital at a target the user
   gave, else at the Core Web Vitals "good" thresholds: LCP 2500 ms, INP
   200 ms, CLS 0.1 (FCP 1800 ms and TTFB 800 ms where those matter). If the
   baseline is already past a ceiling, say so in the result rather than
   loosening it.
5. **Write the config.**

   ```bash
   proxymock test-config new <name>-perf --from <name>-regression
   jq '.rules = [
     {"metricName":"browserJourneyPassPct","type":"TOO_LOW","value":100,"action":"ALERT"},
     {"metricName":"browserLcpP95","type":"TOO_HIGH_VS_BASELINE","value":10,"action":"ALERT"},
     {"metricName":"browserInpP95","type":"TOO_HIGH_VS_BASELINE","value":10,"action":"ALERT"},
     {"metricName":"browserTtiP95","type":"TOO_HIGH_VS_BASELINE","value":10,"action":"ALERT"},
     {"metricName":"browserLcpP95","type":"TOO_HIGH","value":2500,"action":"ALERT"},
     {"metricName":"browserInpP95","type":"TOO_HIGH","value":200,"action":"ALERT"},
     {"metricName":"browserClsP95","type":"TOO_HIGH","value":0.1,"action":"ALERT"}
   ]' proxymock/testconfigs/<name>-perf.json > proxymock/testconfigs/<name>-perf.json.tmp \
     && mv proxymock/testconfigs/<name>-perf.json.tmp proxymock/testconfigs/<name>-perf.json
   proxymock test-config compile <name>-perf >/dev/null
   ```

   The INP goals need a journey that interacts and Chromium. A metric no
   journey reported is not a missed goal, so check the summary shows INP and
   TTI before relying on their gates. proxymock web's Test configs editor
   writes the same goals ("rose above the baseline by more than").

6. **Prove a budget can fail.** Run once with one budget set impossibly low
   (e.g. `browserLcpP95 TOO_HIGH 1`) and confirm a nonzero exit and the missed
   goal in the output, then restore it. A budget that cannot fail is not a gate.
   If the goal reads `NOT EVALUATED` instead, the local proxymock build does
   not evaluate browser goals: upgrade it, or run the perf gate in a cluster.
7. **Show what changed.** Compare a run with its baseline journey by journey:
   `proxymock report --in proxymock/results/<run> --baseline proxymock/results/<baseline> --format prompt`
   ends with the run's p95 of each vital and the journeys that got slower
   (`--format json` carries it as `browser`). In `proxymock web`, the Report
   view's compare mode shows a Web vitals section, and each journey in the
   Browser journeys view shows LCP, INP and TTI over its recent runs. A change
   counts once it is past run-to-run jitter: 10% and 50 ms (0.05 for CLS).

Third-party scripts (analytics, chat, error reporting, A/B tools) dominate and
randomize vitals. Block them with `--browser-block '<glob>'` (repeatable) in
both the baseline and the gated run, or the comparison is noise.

## Tier B: what the API tier sustains (needs a backend recording)

The requests a browser run captures are the **browser's outbound** calls. A
load replay sends only **inbound** requests, so the browser run's own output
is not a load workload. To load-test the API behind the frontend, record the
backend's inbound traffic **while the journeys drive the frontend**:

- **Backend runs on this machine:** start it under `proxymock record`
  (see [record-traffic](../../record-traffic/SKILL.md)) and point the
  frontend's API base URL at the recorded app's inbound port (4143 by default),
  then run the regression journeys once. Stop the recording. That recording's
  inbound pairs are real user-shaped API traffic; hand it to
  [proxymock-load-test](../../proxymock-load-test/SKILL.md), and to
  [proxymock-perf-container](../../proxymock-perf-container/SKILL.md) to judge
  the number.
- **Backend is a cluster workload with the Speedscale operator:** capture it
  in the cluster while the journeys run (record-traffic's cluster mode), then
  run the snapshot in **load** mode with
  [run-snapshot-replay](../../run-snapshot-replay/SKILL.md).
- **Neither** (a third-party or production-only API you cannot record): report
  Tier B as **untested**. Do not load a shared or production API from a
  laptop to stand in for it.

Report both tiers in the result: Tier A's p95 vitals and pass percent, Tier B's
p95/p99 latency, rps and failed count, or "untested" with the reason.
