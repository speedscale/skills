# Making journeys repeatable against a recording

An isolation test replays a journey against the answers its recording run
got. A journey passes only when every call it makes in the replay is one the
recording run made, byte for byte where the mock compares: method, host,
path, each query parameter and the body. Everything below is about making
the second run ask exactly what the first one did.

## What the runner already pins

`proxymock journeys record` writes these into the isolation test config, and
every replay applies them in each browser context before the page loads:

| Setting (`generator.browser.isolation`) | Effect |
| --- | --- |
| `clockTime`, `clockRunning` | `Date.now()` and `new Date()` start at the recording's time when each journey starts and run on from there, so a "last 15 minutes" query asks for nearly the window the recording answered. The mock counts times within 5 minutes of the recorded ones as equal (epoch seconds, milliseconds and nanoseconds, RFC 3339 strings, protobuf Timestamps), so those few seconds never miss. `journeys record --clock-fixed` stops the clock instead, for an app whose requests must carry identical times; most apps stall on a clock that never moves, because debounce and scheduling code compares `Date.now()` values. |
| `randomSeed` | `Math.random()`, `crypto.randomUUID()` and `crypto.getRandomValues()` in the page return the same sequence on every page load, so client-made request IDs and idempotency keys match. |
| `recordedBaseUrl` | Calls the page makes to its own origin (a dev server's `/api` proxy, or an app served beside its API) are recorded under that host, and a replay against the frontend at another address sends them as if to it. It is also the default target when none is given. |
| `frontendPaths` | Same-origin path prefixes that hold the frontend's own files, such as translations its code fetches (`/locales/`). Fetch and XHR calls under them load from the frontend under test, like its pages and scripts, so a changed string in the build shows up in the replay. `journeys record` fills it from the recording, and counts a path only when every recorded call under it is a GET for a file with an extension, answered with an `ETag` or `Last-Modified`. Add a path by hand only for the frontend's own files: a call under one is never answered from the recording, so an API path here reaches its real backend. |
| `enabled` | Fail closed. A call the recording cannot answer gets an error, never a real host, and fails the journey that made it, even when the journey's own assertions pass. A dev server's hot reload socket is part of the frontend and passes through: Vite's, Next.js's, the Angular CLI's and sockjs-node's are recognized, and any other, such as webpack-dev-server's default `/ws`, goes in `frontendSockets` (apps use `/ws` for their own sockets too, so it is never assumed). |
| (any of the above) | Each journey waits, when it ends, for the calls its last steps started (up to 10 seconds), in the recording run and every replay, so both see the same calls. |

The same settings are flags on `proxymock replay` and
`proxymock cluster replay start` for a one-off run: `--browser-isolated`,
`--browser-clock`, `--browser-clock-running`, `--browser-random-seed`,
`--browser-recorded-url`.

## What the journey itself must do

- **Fixed test data.** Names, search terms, quantities and dates the journey
  types are constants. `randomUUID()`, `Date.now()` or faker in the spec run
  in Node, which the runner does not pin: a "rename to `smoke-<uuid>`" step
  sends a body the recording never saw. Use `'smoke-renamed'`.
- **No calls of its own to the backend.** `page.request`, `request.newContext`
  and fetches from `globalSetup` are made by the test, not the app: they
  either miss or reach a real host. Assert through the page. Seed data the
  journey needs is data that already existed when the recording was made.
- **Explicit time ranges where the app takes them.** A page that reads its
  window from the URL (`?from=2026-12-02T16:00Z&to=...`) asks for the same
  window every run, whatever the clock says. Open such pages with the range
  in the URL rather than clicking "last 15 minutes"; the clock pin and the
  mock's 5-minute tolerance then never come into it.
- **No dependence on the real date.** An assertion such as "shows today's
  date" compares with Node's clock, not the page's. Assert against the
  recorded time, or a value the page shows.
- **Same path every run.** First-visit banners, feature-flag rollouts, A/B
  buckets and cookie consent prompts decide which calls the page makes. Pin
  them in the storage state (`localStorage` flags, cookies) so the recording
  run and every replay take the same branch.
- **Waits on outcomes, not time.** `waitForTimeout` hides calls still in
  flight when the journey ends; those calls may land in one run and not the
  next. Wait on what the user sees (`expect(...).toBeVisible()`) or the call
  (`page.waitForResponse`).
- **No same-origin streams.** An `EventSource` or WebSocket to the frontend's
  own origin cannot be answered from a recording and is refused in an
  isolated run. One to another host is proxied and answered like any call.
  Live-tail features need a journey that does not open them, or their stream
  blocked with `--browser-block` when the page works without it.
- **Third-party scripts.** Tag managers, ad pixels, product analytics, session
  recorders, RUM and web fonts are recorded with everything else, but their
  beacons carry IDs and timestamps the runner does not control (they often
  run in iframes or workers). Load the app once and list every host that is
  not the app or its API, then block them all in the sign-in config's
  `generator.browser.blockPatterns`, such as
  `**/www.googletagmanager.com/**`, `**/*.linkedin.com/**`,
  `**/*.datadoghq.com/**` and `**/fonts.gstatic.com/**`. A first-party proxy
  for an analytics tool (`i.example.com` in front of PostHog) counts too.
  Pass the same patterns as `--block` to `journeys discover --author` and
  `journeys create --live`, so they are blocked while journeys are written
  as well.
- **Read-only unless agreed.** Writing journeys are recorded against the real
  backend once. Run them only where the user said writes are safe, with
  fixed names, and keep them in their own directory so they can be left out.
  `journeys discover --author` and `journeys create --live` block any call
  that may change data unless `--allow-writes`: every method but GET, HEAD and
  OPTIONS, except gRPC, gRPC-web and Connect calls whose method name starts
  with a read verb (Get, List, Retrieve, Search, Query, Preview, Compare,
  Analyze, Export and the others `journeys create --help` lists) and GraphQL
  queries. A read RPC named otherwise (`ServiceSaturation`) is blocked too,
  and the result names it: check the contract or the server's code, and pass
  it in `--reads` when it only reads. Never reach for `--allow-writes` to get
  past a read.

## Calls the mock compares loosely or not at all

- Headers are not compared, so tokens, cookies and tracing headers may
  differ from the recording.
- JSON bodies are compared after sorting keys, so key order does not matter.
- gRPC-web and Connect unary bodies are decoded and compared as messages.
  Connect streaming bodies are compared as raw bytes.
- A value that legitimately changes every run (a nonce the server issues and
  the page echoes back) needs the mock to match that field loosely: hand it
  to `improve-mock-match-rate` rather than editing the recording by hand.
