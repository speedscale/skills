# Porting Playwright specs to the browser runner

Speedscale's browser runner (`proxymock replay --browser`, and the generator in
a cluster) runs plain `@playwright/test` specs. A `playwright.config.*` at the
**root of the journeys directory** is honored: its projects (browsers,
devices, setup projects), retries, `use`, `expect` and snapshot settings carry
over. The runner then overrides the few settings it must control, listed
below. A config anywhere else (for example one level up, next to
`package.json`) is not read: move it, or copy the settings you need into one
at the journeys root.

Run settings override the config without editing it: `--browser-engines`,
`--browser-devices`, `--browser-project`, `--browser-retries`,
`--browser-fail-on-flaky`, `--browser-video`, `--browser-shard`,
`--browser-viewport`, `--browser-locale`, `--browser-timezone`,
`--browser-color-scheme`, `--browser-permissions` and `--browser-geolocation`
on `proxymock replay` and `proxymock cluster replay start`, or the matching
`generator.browser` fields in the test config.

## What the runner overrides

| Runner behavior | What the journeys must do |
| --- | --- |
| `use.baseURL` = `--test-against` / `--target` (or `generator.browser.baseUrl`) | Navigate with paths: `page.goto('/orders')`, `toHaveURL(/\/orders/)`. An absolute URL to the frontend pins the journey to one environment. |
| Always headless; the config's projects decide the browsers | Chromium, Firefox and WebKit all run, locally (install them with `npx playwright install`) and in a cluster (the generator image ships all three). Branded `chrome` and `msedge` channels run only where they are installed, so not in a cluster. |
| `forbidOnly: true`; `fullyParallel: true` and `retries: 0` unless the config says otherwise | Every test independent of order and of other tests' data. No `test.only`. With retries, a test that passes on a retry is reported **flaky** and counts as passed (`--browser-fail-on-flaky` counts it as failed). Fix flaky journeys before they join a gate. `test.describe.configure({ mode: 'serial' })` still works inside one file, for a genuinely ordered flow. |
| `trace: retain-on-failure`, `screenshot: only-on-failure` unless the config sets them; `video` from the config or `--browser-video` | Nothing to do; failed journeys keep a trace (open it with `npx playwright show-trace`). Videos and traces of passing runs are kept too when the config asks for them. |
| `outputDir` and `reporter` replaced | Nothing to do. |
| `serviceWorkers: 'block'` | An app that needs its service worker (offline mode, push) cannot be tested on that path. |
| `journeyTimeout` from the test config, else Playwright's default (30s) | Set `generator.browser.journeyTimeout` (e.g. `"120s"`) for slow flows rather than `test.setTimeout` everywhere. |
| `webServer` dropped | Start the app yourself before the run; the runner targets the base URL it was given. |
| Setup projects run; `globalSetup` and `globalTeardown` run outside the browser | A login setup project (`dependencies: ['setup']` saving `storageState`) works, and runs first even with `--browser-engines` or `--browser-devices`. Its requests go through the mocks like any journey's. `globalSetup` code runs in Node without the runner's proxy, so it reaches real backends: prefer a setup project, or the runner's storage state (below). |
| Env vars come only from `generator.browser.env` | A `process.env` read finds nothing unless the test config sets it. Constants live in a small helper file inside the journeys directory; credentials a login setup project types go in `generator.browser.env` as `${{secret:...}}` references (see Sign-in). |

`use` options in the config carry over: `viewport`, `locale`, `timezoneId`,
`colorScheme`, `testIdAttribute`, `extraHTTPHeaders`, `permissions`,
`geolocation`, devices from `devices[...]`. The run settings above override
them for one run.

## Screenshots, ARIA snapshots and accessibility

- `toHaveScreenshot` and `toMatchAriaSnapshot` compare against baselines
  beside the spec, as Playwright does. `--browser-update-snapshots
  missing|changed|all` on `proxymock replay` writes the baselines the run
  produced back into the journeys directory.
- Baselines are named per browser and platform by default
  (`home-chromium-darwin.png`), so baselines made on a Mac never match a
  cluster's Linux browsers. For cluster runs, let the first cluster run fail,
  then accept its images from the report (Journeys tab, **Accept as
  baseline**), which stores them with the snapshot's journeys.
- `--browser-a11y` (MCP: `browser-a11y` / `browser_a11y`) scans every page
  each journey shows with axe-core, with no code in the journeys;
  `--browser-a11y-fail-on serious` fails a journey with a serious or critical
  violation, or gate the run with a `browserA11yCriticalCount` goal. Call
  `@axe-core/playwright` inside a journey only to check one element or state.
  axe-core comes from `@axe-core/playwright` installed beside the journeys,
  and in a cluster from the generator image.

## What ships to a cluster

A cluster or cloud run packs the journeys directory into the snapshot:
`.ts .tsx .js .jsx .mjs .cjs .mts .cts .json .csv .txt .yml .yaml` files (5 MB
total), the journeys' `playwright.config.*`, and `.png .jpg .jpeg` screenshot
baselines (15 MB total). `node_modules`, `.git`, `test-results` and reports are
skipped. The generator image supplies `@playwright/test` (pinned to the
image's version, 1.62.x at the time of writing) and `@axe-core/playwright`.

- **Imports:** only `@playwright/test`, `@axe-core/playwright` and relative
  files *inside* the journeys directory. A helper that imports the app's source (`../src/...`), generated
  API clients, or any other npm package works locally but fails in a cluster.
  Copy the few types or constants you need into a helper in the journeys
  directory instead.
- **Fixtures:** test data as `.json`, `.csv` or `.txt` beside the spec.
  `setInputFiles` with an image or PDF does not ship; generate the file in the
  test (`{ name, mimeType, buffer }`) or keep that journey local-only.
- **Version:** use only APIs available in the image's Playwright version.
  Locally, the journeys' nearest `node_modules/@playwright/test` wins, and its
  Chromium must be installed (`npx playwright install chromium`).

## Sign-in

The runner loads `generator.browser.storageState` into every journey's
context. Values may contain `${{secret:<name>/<key>}}` (resolved from secrets
the operator mounts) or `${{token:<name>}}` (minted once before the run by a
`token_fetch` or `oauth_client_credentials` transform in
`generator.browser.tokens`). Check the exact field names with
`proxymock test-config meta`.

- Find how the app keeps its session: a cookie (name, path, `Secure`,
  `HttpOnly`, `SameSite`), or a token in `localStorage`. Read the login code
  and the server's session handler; do not guess.
- Cookies need a `domain`. A `__Host-` cookie must not have one, so it may be
  rejected. If so, seed the token into `localStorage` and have a small helper
  in the journeys directory trade it for the session the way the app does
  (for example `page.request.post('/session', { headers: { Authorization } })`).
- Tokens are minted once and never refreshed. Keep the whole run shorter than
  the token lifetime.
- The session appears in captured `Cookie`/`Authorization` headers and in a
  failed journey's trace. Use a dedicated test identity with least privilege,
  and DLP for cloud runs. Never put a real user's credentials in a journey, a
  test config you commit, or a command line.
- **Several users.** Give each user a role in `generator.browser.roles`: a
  `name`, its own `storageState` and `tokens`, and the Playwright `projects`
  that sign in as it. A role is also written to `playwright/.auth/<name>.json`
  in the staged journeys (or its `file`), so journeys written from
  Playwright's auth guide load it unchanged: a project's `storageState`,
  `test.use({ storageState })`, or `browser.newContext({ storageState })` for
  a second user in one journey. A login setup project that saves the same
  file runs first and overwrites the role, so drop that dependency when a
  role replaces it.
- **One account per worker.** When parallel journeys collide on one account
  (a cart, a draft, a rate limit), give the role `identities`, each with its
  own `storageState` and `tokens`. Worker N signs in as identity N modulo the
  count. Have at least as many identities as `--browser-workers`.
- The report names the role each journey signed in as (`as admin`, `as buyer
  #2`), so a journey failing as the wrong user shows it.
- **Login page, MFA and SSO.** When no storage state or token will do, port
  the team's login setup project and have it read its credentials from
  `generator.browser.env`: `"SHOP_PASSWORD": "${{secret:shop-login/password}}"`
  and `process.env.SHOP_PASSWORD` in the spec. For an authenticator app, a
  variable set to `${{totp:<name>/<key>}}` (the whole value) holds a current
  code before every journey; the secret is the base32 key or `otpauth://`
  URI. Values from secrets and tokens are `[redacted]` in steps, errors and
  recorded requests, but a failed setup project's trace still shows them:
  set `use: { trace: 'off' }` on the setup project. For SSO, list the
  identity provider's host in `generator.browser.proxyBypass` when the login
  must reach the real provider; providers that block headless browsers
  (Conditional Access, bot detection) need a test user exempt from them.
  Codes sent by email or SMS are not supported: ask the user for a test
  account with an authenticator app, a passkey, or a storage state instead.
- **Passkeys.** Put a passkey registered for a test user in a storage state's
  `passkeys` (`rpId`, `id`, `userHandle`, `publicKey`, and `privateKey` as a
  `${{secret:...}}` reference). Playwright's virtual authenticator answers
  the site's passkey prompt with it; it needs `@playwright/test` 1.61+.
- Make the first journey an **auth canary**: it asserts the signed-in user (or
  tenant) is the expected test identity. Every other journey failing on a
  login page is then explained by one red line, and a wrong environment is
  caught before anything else runs.

## Read-only vs writing journeys

Keep two directories and pass only one to `--browser`:

- `read-only/`: navigates, filters, opens details, and asserts. Safe against
  shared environments. Enforce it rather than trusting it: a helper that
  `page.route`s the app's write endpoints (or everything that is not a GET or
  a known read RPC) to abort and fail the test.
- `writes/`: creates, edits, deletes. Each test creates what it changes with a
  unique name and deletes it in `afterEach`. Run only against environments the
  user said are safe for writes, never production.

## Selectors

Prefer `getByRole`, `getByLabel`, and `getByText` on user-visible text, then
the app's existing `data-testid`s. Do not invent CSS chains against generated
class names. If a needed element has no accessible name or test id, add one
in the app in a separate small change, following the app's existing naming.
Replace `waitForTimeout` with a web-first assertion
(`await expect(locator).toBeVisible()`); fixed waits make a performance run
measure the sleep.
