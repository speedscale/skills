# Contributing

The skills in `skills/` are generated, not edited here. Each one ships inside the proxymock binary and lives in the Speedscale monorepo under `speedctl/mcp/skills/`. A proxymock release mirrors them into this repository with `proxymock mcp skills export`, replacing every skill listed in `skills/.proxymock-managed`. A change made to a skill in this repository is overwritten by the next release, so make skill changes in the monorepo.

This repository owns:

- `README.md` and this file
- `.claude-plugin/marketplace.json` and `.claude-plugin/plugin.json`, the Claude Code plugin and marketplace. They set no `version`, so Claude Code versions installs by commit and each skill sync is a new version users can update to. Do not add one.
- `plugin.json`, `.agents/plugins/marketplace.json` and `assets/icon.png`, the Codex and ChatGPT plugin and its directory listing. Codex caches installs by `version`, which tracks the proxymock release whose skills are in `skills/`; the release sync sets it.
- Both plugins discover every directory under `skills/`, so adding or removing a skill needs no manifest change.
- `scripts/check-skills.sh` and `scripts/check-manifests.py`, which CI runs on every change. `check-skills.sh` also runs `claude plugin validate` through `npx`. Run the checks locally before pushing:

```bash
sh scripts/check-skills.sh
```

To see the skills a proxymock build ships before a release, export them into a scratch directory:

```bash
proxymock mcp skills export --dir /tmp/skills
proxymock mcp skills list --dir /tmp/skills
```

## Directory packages

Use the public [repository](https://github.com/speedscale/skills) for [Claude](https://claude.ai/directory/manage) and [Cursor](https://cursor.com/marketplace/publish). Claude uses `.claude-plugin/plugin.json`. [Cursor accepts the root manifest](https://cursor.com/docs/plugins/building#submitting-a-plugin), so the same skill export serves both clients.

The [OpenAI plugin portal](https://platform.openai.com/plugins) takes a ZIP. Keep [desktop execution](https://developers.openai.com/plugins/deploy/desktop-only) enabled because the skills run local commands. The package includes skills only. Users configure the optional MCP server separately.

From a clean checkout of the release commit, check the manifests and package the tracked files. The last validation command uses the Grok Build CLI. Choose a new output path outside the checkout for each release.

```bash
sh scripts/check-skills.sh
claude plugin validate --profile directory .
agent plugin validate .
archive=$(mktemp -d)/speedscale.zip
git archive --format=zip --output="$archive" HEAD plugin.json assets LICENSE 'skills/*/*'
unzip -t "$archive"
```
