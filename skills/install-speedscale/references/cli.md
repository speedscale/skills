# CLI reference: speedctl and proxymock

Read this when the local path in SKILL.md needs OS-specific commands, when a
binary is present but on the wrong path, or when authentication misbehaves.

## Contents

1. Prerequisites per OS
2. How the install scripts behave
3. Homebrew tap
4. Windows
5. Config file and API key locations
6. `init` flags and behaviours
7. Version pinning and upgrades

## 1. Prerequisites per OS

Install only what the preflight reported missing. Everything here is
user-space unless marked `sudo`.

### macOS

```bash
# Homebrew present:
brew install kubectl helm
# No Homebrew, and the user does not want it:
mkdir -p ~/.local/bin
v=$(curl -fsSL https://dl.k8s.io/release/stable.txt) && p=darwin/$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
curl -fsSLO "https://dl.k8s.io/release/$v/bin/$p/kubectl" -O "https://dl.k8s.io/release/$v/bin/$p/kubectl.sha256"
echo "$(cat kubectl.sha256)  kubectl" | shasum -a 256 -c && chmod +x kubectl && mv kubectl ~/.local/bin/
curl --proto '=https' --tlsv1.2 -fsSLo get-helm-3 https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 && HELM_INSTALL_DIR="$HOME/.local/bin" USE_SUDO=false bash get-helm-3
rm -f kubectl.sha256 get-helm-3
```

`curl`, `openssl`, and `shasum` ship with macOS.

### Linux (Debian/Ubuntu, RHEL/Fedora, Alpine)

`curl` and one of `openssl`/`shasum` are required by the Speedscale install
scripts (checksum verification). If missing, they need the system package
manager and therefore `sudo`; ask first:

```bash
sudo apt-get update && sudo apt-get install -y curl openssl      # Debian/Ubuntu
sudo dnf install -y curl openssl                                  # RHEL/Fedora
sudo apk add curl openssl                                         # Alpine
```

kubectl and Helm without sudo:

```bash
mkdir -p ~/.local/bin
v=$(curl -fsSL https://dl.k8s.io/release/stable.txt) && p=linux/$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
curl -fsSLO "https://dl.k8s.io/release/$v/bin/$p/kubectl" -O "https://dl.k8s.io/release/$v/bin/$p/kubectl.sha256"
echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c && chmod +x kubectl && mv kubectl ~/.local/bin/
curl --proto '=https' --tlsv1.2 -fsSLo get-helm-3 https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 && HELM_INSTALL_DIR="$HOME/.local/bin" USE_SUDO=false bash get-helm-3
rm -f kubectl.sha256 get-helm-3
```

Make sure `~/.local/bin` is on `PATH` (most modern distros add it when the
directory exists; a fresh login may be required). Distribution packages
(`apt install helm`) are frequently stale; prefer the script. The kubectl
line stops on a checksum mismatch, and the Helm script checks the checksum
of the Helm release it downloads.

### Windows

Native PowerShell runs proxymock, speedctl, kubectl and Helm. Install the Speedscale CLIs with the PowerShell installers in section 4.

```powershell
winget install Kubernetes.kubectl Helm.Helm
```

WSL2 also works: inside it, follow the Linux column. A kubeconfig on the Windows side can be
reused from WSL via `export KUBECONFIG=/mnt/c/Users/<name>/.kube/config`.

## 2. How the install scripts behave

Both scripts (`downloads.speedscale.com/speedctl/install` and
`downloads.speedscale.com/proxymock/install-proxymock`) are plain POSIX `sh`
and are downloaded to a file before they run, so they can be read first and a
failed download runs nothing.

What they do, in order:

1. Detect OS (`Darwin`, `Linux`; `CYGWIN/MINGW/MSYS` is Windows) and arch
   (`x86_64` -> `amd64`, `arm*`/`aarch64` -> `arm64`). Anything else exits 1.
2. Require `openssl` or `shasum` for checksum verification.
3. Download `<name>-<os>-<arch>` (or a pinned `<version>/<name>-<os>-<arch>`)
   into a temp dir, fetch the `.sha256`, compare, abort on mismatch.
4. Move it to `$INSTALLROOT/<name>` (`INSTALLROOT` defaults to
   `~/.speedscale`) and `chmod +x`. No sudo, no system paths.
5. If the binary already existed and matched the latest checksum, print
   "already the current version" and skip the download (the speedctl script
   also wants a config file for this).
6. If neither `~/.speedscale/config.json` nor the legacy `config.yaml` exists
   and `SPEEDSCALE_API_KEY` is set, it runs `<name> init` for you. Without the
   variable the proxymock script stops there, since proxymock works locally
   without an account, and the speedctl script leaves `init` to you.

Consequences worth knowing:

- The scripts never modify `PATH`. You must add `~/.speedscale` yourself.
- Setting `SPEEDSCALE_API_KEY` before running the script makes it
  self-initialize non-interactively. Convenient in CI; in an agent session
  prefer the explicit `init --api-key "$SPEEDSCALE_API_KEY" -y` so the step
  is visible.
- Version pin: `sh "$f" v2.5.978`. Match the operator
  chart's `appVersion` when a customer wants CLI and cluster in lockstep;
  otherwise latest is fine, the CLI is backward compatible with older
  operators.
- Re-running the script is the upgrade path for proxymock. speedctl also has
  `speedctl update [version]`.

## 3. Homebrew tap

```bash
brew update
brew install speedscale/tap/speedctl
brew install speedscale/tap/proxymock
```

brew installs into its own prefix and handles `PATH`. Do not also run the
script; two copies of the binary in different directories is the most common
"I upgraded but the version did not change" complaint. If both exist,
`which -a speedctl` shows the order; remove the one the user did not intend.

## 4. Windows

Native Windows uses PowerShell installers. They work from PowerShell, cmd or Git Bash and need no administrator rights:

```bash
powershell -NoProfile -NonInteractive -Command "irm https://downloads.speedscale.com/proxymock/install-proxymock.ps1 | iex"
powershell -NoProfile -NonInteractive -Command "irm https://downloads.speedscale.com/speedctl/install-speedctl.ps1 | iex"
```

Each one downloads the `.exe` and its `.sha256`, compares the checksums, installs to `%USERPROFILE%\.speedscale` (override with `INSTALLROOT`), adds that folder to the user Path and updates the PowerShell session it runs in. Run as shown above, that session is a child process that exits, so your own shell still lacks the folder: in Git Bash run `export PATH="$PATH:$(cygpath -u "$USERPROFILE")/.speedscale"` before calling the CLIs. A running copy, such as an MCP server, does not block an upgrade. Re-running is the upgrade path, as with the sh scripts. Like the sh scripts, they run `init` when `SPEEDSCALE_API_KEY` is set; the speedctl one also does in an interactive shell, and `-NonInteractive` above keeps it from waiting on a prompt in yours.

The skill's scripts (`scripts/*.sh`) and shell snippets are POSIX sh: on native Windows run them from Git Bash. In PowerShell, `"$SPEEDSCALE_API_KEY"` is an unset PowerShell variable rather than the environment variable, so `init --api-key "$SPEEDSCALE_API_KEY"` would send an empty key. `scripts/apikey.sh` also needs `python3` or `jq` (`winget install jqlang.jq`).

On a Windows desktop, `proxymock init` offers to add the proxymock CA to the user's Trusted Root store, and Windows shows a Security Warning dialog for the user to confirm. That is the step .NET, SQL Server drivers and other clients that use the Windows certificate store need for HTTPS. `init` offers it only when it runs in a terminal with someone at it, so it is skipped when init ran from your shell (the installer runs init itself when `SPEEDSCALE_API_KEY` is set, and so does the `--api-key` step in SKILL.md) and when an existing config meant init did not run at all. In those cases, and if the user declined it or the machine is headless, point them at https://docs.speedscale.com/proxymock/getting-started/language-reference/#windows-tls-trust.

Pin a version (same pattern for speedctl with its installer URL):

```bash
powershell -NoProfile -NonInteractive -Command "& ([scriptblock]::Create((irm https://downloads.speedscale.com/proxymock/install-proxymock.ps1))) v2.5.1476"
```

If the installer URL returns 403 or 404, the release that publishes it is not out yet. Install manually in PowerShell, verifying each checksum and changing only the user Path. Drop `speedctl` from the list when the cluster path is not needed:

```powershell
$dir = "$env:USERPROFILE\.speedscale"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
foreach ($name in 'proxymock', 'speedctl') {
  $exe = Join-Path $dir "$name.exe"
  curl.exe -fsSL "https://downloads.speedscale.com/$name/$name.exe" -o "$exe.new"
  $want = ((curl.exe -fsSL "https://downloads.speedscale.com/$name/$name.exe.sha256") -split '\s+')[0]
  if ((Get-FileHash -Algorithm SHA256 -LiteralPath "$exe.new").Hash -ne $want) { throw "$name checksum mismatch; nothing installed" }
  Move-Item -Force -LiteralPath "$exe.new" -Destination $exe
}
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
$userPath = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
$entries = $userPath -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }
if ($entries -notcontains $dir) {
  $key.SetValue('Path', (($userPath.TrimEnd(';') + ";$dir").TrimStart(';')), [Microsoft.Win32.RegistryValueKind]::ExpandString)
  [Environment]::SetEnvironmentVariable('SPEEDSCALE_INSTALL_REFRESH', '1', 'User')
  [Environment]::SetEnvironmentVariable('SPEEDSCALE_INSTALL_REFRESH', $null, 'User')
}
$key.Close()
```

It edits the registry value directly, as the installers do, and sets and clears a throwaway variable only so Windows tells open applications that the environment changed. Never write `$env:Path` back to the user Path: it is the merged machine and user Path, and saving it copies every machine entry into the user's. Never round-trip the user Path through `[Environment]::GetEnvironmentVariable` and `SetEnvironmentVariable` either: that saves it as a plain string with every `%VAR%` entry resolved for good.

The shell that ran this does not see the new Path: call the binaries by full path or open a new terminal, then run `init` as in the init step of SKILL.md.

WSL2 remains an option: install and run the app inside it with the Linux steps.

The native installers are new and less exercised than the sh scripts; tell the user which one you ran. Windows MCP clients sometimes
fail to spawn `proxymock.exe` as a child process; if the client hangs on
startup, run `proxymock mcp run --http` and configure the client with the
HTTP URL from `proxymock mcp json --http` (both default to port 7799; pass the
same `--port` to each to change it).

## 5. Config file and API key locations

- Home: `~/.speedscale` unless `SPEEDSCALE_HOME` is set (`--home` on `init`).
- Config: proxymock and speedctl read `~/.speedscale/config.json`; a legacy
  `config.yaml` is used only when no `config.json` exists. `proxymock version` prints the file in use, and the `--config` help
  text names the same default. A new `init` writes JSON. Structure: `current-context`, `contexts[]` (each with `name`,
  `tenant`, `app-url`), `tenants[]` (each with `name`, `apikey`). The API key
  for the active context is the `apikey` of the tenant whose `name` equals
  the current context's `tenant`. `scripts/apikey.sh` does this lookup.
- Backups: `init` renames an existing config to `config.<unixtime>.yaml`
  unless `--overwrite`.
- Env override: `SPEEDSCALE_API_KEY` (and `SPEEDSCALE_APP_URL`) take effect
  for both CLIs without a config file; `init` writes them into the rcfile
  unless `--no-rcfile-update`.
- Certificates: `~/.speedscale/certs/` is created by `init` (`EnsureTLSCerts`)
  and used by proxymock for TLS interception. Missing certs after a partial
  init are fixed by re-running `init`.

## 6. `init` flags and behaviours

```
speedctl init | proxymock init
  --api-key <key>        non-interactive; otherwise a browser sign-in flow
  -y, --yes              answer yes to optional prompts (rcfile update, MCP install into detected clients)
  --home <dir>           speedscale home (default ~/.speedscale)
  --rcfile <file>        shell rc to update (default: current shell's)
  --no-rcfile-update     do not touch the rcfile
  --overwrite            replace an existing config instead of backing it up
  --quiet                only fatal errors; ALSO suppresses the MCP client install step
  --app-url <host>       for non-default Speedscale environments (BYOC, on-prem)
```

Behaviours:

- proxymock needs `init` only for Speedscale cloud and CI. Without a config
  file it runs local commands without an account.
- Browser flow requires a human; it cannot be completed from an agent shell.
  Ask the user to run it in their terminal, then continue.
- Non-interactive init (`--api-key`) is a paid feature for proxymock (Pro or
  Enterprise). Free-tier users must use the browser flow once; after that the
  config file works everywhere.
- `init` only authenticates; it does not touch coding agents. Connect one
  with `proxymock mcp install --client <client>` (claude-code, codex, copilot,
  vscode, antigravity, kiro, cursor, claude-desktop, gemini, opencode,
  kilo-code, hermes-agent).
- Enterprise users whose org already has a tenant are auto-joined when they
  sign in with their corporate email; a tenant that "looks empty" usually
  means the email domain is not mapped yet (support@speedscale.com).

Verification that does not leak the key:

```bash
speedctl check                 # config + API reachability + tenant summary
speedctl config current-context
```

## 7. Version pinning and upgrades

| Action | Command |
| --- | --- |
| Show versions | `speedctl version` (client + cloud), `proxymock version` |
| Upgrade speedctl | `speedctl update` or `brew upgrade speedctl` |
| Pin speedctl | `speedctl update v2.5.978` or the script with `v2.5.978` |
| Upgrade proxymock | re-run the install script or `brew upgrade proxymock` |
| Release notes | https://docs.speedscale.com/reference/release-notes/ |

`speedctl` warns when the client is older than the cloud; that is a nudge,
not a failure. Clusters and CLIs can differ by many patch versions.
