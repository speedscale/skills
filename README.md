# Speedscale agent skills

An API can return HTTP 200 even when the order status changes from `created` to `pending`. [Speedscale](https://speedscale.com) checks your changes against recorded customer traffic. Use [proxymock](https://speedscale.com/proxymock/) to replay requests locally with dependencies mocked. Compare the response bodies as well as the status codes.

## Check an API change

[Install the skills](#other-ways-to-get-the-skills) in an agent with shell access. Open your application's directory. If you have a reviewed recording from a working build, ask your agent to use [proxymock-regression-test](skills/proxymock-regression-test/SKILL.md).

```text
Did my change break an existing API? Replay the recording against my local build with dependencies mocked. Keep the baseline unchanged. Show which fields changed and rerun the check after the fix.
```

[Try the order example in Node.js](https://speedscale.com/blog/choose-api-regression-test-data/?utm_source=github&utm_medium=referral&utm_campaign=order_regression&utm_content=skills_readme#reproduce-the-order-regression-locally). Ask your agent to replay the eight saved requests and find the two responses with the wrong order status. Then restore `created` and check that all eight match.

For a guided setup, follow the [regression tutorial](https://docs.speedscale.com/proxymock/agent-tutorial/regression-test/) with [mock-lab](https://github.com/speedscale/mock-lab/tree/main/tutorial).

## Install Speedscale with your agent

Installing the skills gives your agent instructions. To install the CLI, ask your agent to follow the [install skill](skills/install-speedscale/SKILL.md).

```text
Install proxymock for local use. Fetch https://raw.githubusercontent.com/speedscale/skills/main/skills/install-speedscale/SKILL.md and the references and scripts it links to. Follow the local setup steps. Ask before changing any agent configuration. Never print an API key.
```

Local recording, mocking and replay need no Kubernetes cluster. proxymock versions after v2.5.1677 also need no account for local use. On v2.5.1677 or older, run `proxymock init` in your terminal and complete the browser sign-in first. CI and Speedscale cloud need an API key on every version. See the [installation guide](https://docs.speedscale.com/proxymock/getting-started/installation/).

For cloud snapshots and reports, you also need a Speedscale account and `speedctl`. If you want to record or replay traffic in a Kubernetes cluster, the install skill can help you install the Speedscale Operator.

## Codex and the ChatGPT desktop app

These commands need the Codex CLI (`npm install -g @openai/codex`). Add this repository as a plugin marketplace, then install the plugin:

```bash
codex plugin marketplace add speedscale/skills
codex plugin add speedscale@speedscale-skills
```

Quit and reopen the ChatGPT desktop app so it picks up the plugin, then open your project's folder. The plugin appears in Settings under Plugins. Ask ChatGPT to use the install skill:

```text
Use $install-speedscale to set up Speedscale for my project. Check what is already installed and tell me which components I need. Ask before changing a Kubernetes cluster. Never print my API key.
```

You can also use `$install-speedscale` later for an upgrade or repair. Run `codex plugin marketplace upgrade speedscale-skills` to pick up new plugin releases.

The skills run `proxymock` on the machine where your service runs, so they need an agent with shell access there. ChatGPT on the web and mobile can't use them.

## Other ways to get the skills

| Route | Command |
| --- | --- |
| Claude Code plugin | `/plugin marketplace add speedscale/skills` then `/plugin install speedscale@speedscale-skills` (each skill sync is a new version; run `/plugin marketplace update speedscale-skills` or turn on auto-update for the marketplace to get it) |
| Codex plugin | `codex plugin marketplace add speedscale/skills` then `codex plugin add speedscale@speedscale-skills` |
| Cursor | `npx skills add speedscale/skills -a cursor` |
| Kiro CLI | `npx skills add speedscale/skills -a kiro-cli` |
| Any agent, via the skills CLI | `npx skills add speedscale/skills` |
| Already have proxymock | Preview the bundled skills with `proxymock mcp install --client kiro --skills-only --dry-run`. Replace `kiro` with your supported client, such as `claude-code` or `codex`. Remove `--dry-run` to install. |
| Manual | copy `skills/<name>/` into your agent's skills directory |

## Skills

| Skill | What it does |
| --- | --- |
| [`install-speedscale`](skills/install-speedscale/SKILL.md) | End-to-end install: CLIs, prerequisites, API key, operator Helm chart, verification, MCP wiring, upgrades, uninstall |
| [`analyze-replay-report`](skills/analyze-replay-report/SKILL.md) | Explain a cloud report or a local proxymock replay run: verdict, the first failing response, root-cause bucket, and next steps |
| [`record-traffic`](skills/record-traffic/SKILL.md) | Record a service's inbound and outbound traffic, databases included, by wrapping it with `proxymock record`, and confirm every dependency was captured |
| [`improve-mock-match-rate`](skills/improve-mock-match-rate/SKILL.md) | Tune the **mocks** for any technology (HTTP, gRPC, SQL, Redis, Kafka and more): offline fixes to a projected match rate, then an optional re-run that confirms them, including SQL reads served the wrong recorded row |
| [`run-snapshot-replay`](skills/run-snapshot-replay/SKILL.md) | Run a snapshot or recording as a replay, locally or in the cloud, defaulting to where it was recorded, and follow it to a verdict |
| [`tune-snapshot-replay`](skills/tune-snapshot-replay/SKILL.md) | Tune the **tests**: loop until a replay's responses are accurate, changing one thing per run and keeping or reverting it, with progress on disk. Hands mock problems to `improve-mock-match-rate` |

### proxymock quality loop

Run proxymock from the application's directory and pass the recording and target explicitly. Use proxymock v2.5.1109 or newer. The `quality-loop` skill includes a doctor that checks the app's environment.

Start with `quality-loop` when you need help choosing a command. For bundled helpers, resolve the script relative to the installed skill's `SKILL.md`, then invoke it by its absolute path while staying in your app directory. The install location may be outside your project.

| Skill | What it does | Wraps |
| --- | --- | --- |
| [`quality-loop`](skills/quality-loop/SKILL.md) | The entry point: route an intent to the right native command or analysis skill, with the setup playbook, blueprint rules, gotcha catalog, and a `doctor` | builds and execs the native commands |
| [`proxymock-regression-test`](skills/proxymock-regression-test/SKILL.md) | Replay a recording at a target and gate on the per-RRPair verdict (status and body) against a known-good baseline | `proxymock replay --baseline --fail-on-new-mismatch` |
| [`proxymock-verify-fix`](skills/proxymock-verify-fix/SKILL.md) | Prove a bug fix by replaying the incident capture at the fixed build | `proxymock replay --verify-fix` |
| [`proxymock-contract-test`](skills/proxymock-contract-test/SKILL.md) | Check recorded or replayed traffic against an OpenAPI spec; mock a dependency straight from its spec | `proxymock validate`, `proxymock generate` |
| [`proxymock-chaos-mock`](skills/proxymock-chaos-mock/SKILL.md) | Inject faults into a mock: 503s, 429s with `Retry-After`, corrupt bodies, latency, connection faults, exact ratios | `proxymock mock --fault` |
| [`proxymock-load-test`](skills/proxymock-load-test/SKILL.md) | Replay at a target with parallel virtual users; latency percentiles, throughput, match rate, `--fail-if` SLO gates | `proxymock replay --vus --for --fail-if` |
| [`proxymock-perf-container`](skills/proxymock-perf-container/SKILL.md) | Load-test one service with its downstream mocked, and judge the number honestly | `proxymock replay --vus --for --load-test` |
| [`proxymock-compare-results`](skills/proxymock-compare-results/SKILL.md) | Deep before/after comparison of two replay or recording sets; JSON, HTML, and an LLM digest | `proxymock report --baseline`, `proxymock drift` |
| [`proxymock-summarize-recording`](skills/proxymock-summarize-recording/SKILL.md) | Summarize a recording: hosts, endpoints, methods, status mix, volume | `proxymock report --format prompt` |

## How this repo is maintained

Every skill here ships inside proxymock and is mirrored from the Speedscale monorepo (`speedctl/mcp/skills/`) on each proxymock release by `proxymock mcp skills export`, so this repo always matches what the shipped binary installs. `skills/.proxymock-managed` lists the mirrored skills. Change a skill in the monorepo; a pull request that edits `skills/` here is overwritten by the next release. The README, the plugin manifests (`.claude-plugin/` for Claude Code, `plugin.json` and `.agents/plugins/marketplace.json` for Codex and ChatGPT) and the CI check are maintained here. The plugin discovers every directory under `skills/`, so adding or removing a skill needs no manifest change. See [CONTRIBUTING.md](CONTRIBUTING.md).

Docs: https://docs.speedscale.com · Community: https://slack.speedscale.com ·
Support: support@speedscale.com

Licensed under the Apache License 2.0.
