# Terrapod

Terrapod is a small landing pod for your machines: it brings your familiar
shell, editor, runtime, and desktop habits to a fresh Mac or Ubuntu 24.04 VPS.

Under the hood, Terrapod uses chezmoi as the apply engine and keeps package-manager upgrades outside its scope.

## Quick Start

Run the Terrapod first-run installer on a supported machine.

```sh
sh -c "$(curl -fsLS https://raw.githubusercontent.com/juty9026/terrapod/main/install.sh)"
```

The first-run installer installs standard-prefix Homebrew, then installs
`chezmoi` and `gum` through Homebrew before Terrapod Setup. It initializes
`https://github.com/juty9026/terrapod.git`, launches Setup from the checked-out
source repository, and runs the initial declared-state apply only after setup
succeeds. After the initial apply completes, the installer prints
`tpod help` so the short day-to-day command is immediately visible.

Terrapod Setup is the first-run review step. It asks you to choose a Preset,
shows the concrete Terrapod-managed machine-local settings that Preset would
write, lets you customize those settings, and asks for confirmation before it
writes them. If setup is cancelled or fails, the installer stops before the
initial apply and prints a resume command for the checked-out source
repository.

Terrapod Setup is an interactive first-run prompt. Routine Terrapod command
output remains operational and scan-friendly after bootstrap.

Terrapod Setup requires `gum` (the Bootstrap UI Dependency) and an interactive
terminal supported by gum. Missing `gum`, failed gum bootstrap, non-TTY
sessions, `dumb` terminals, and unsupported interactive terminals stop setup
before apply with guidance text. There is no plain text fallback.

You do not need to install `chezmoi` manually before running this installer.

After bootstrap, use `tpod` for normal checks and source updates.

```sh
tpod status
tpod doctor
tpod update
```

## What Terrapod Carries

- Machine profiles for a macOS terminal workstation and an Ubuntu 24.04 VPS.
- Presets that unfold into concrete machine-local settings.
- Optional stacks for rich editor configuration, macOS-only AI CLI tools, and development workspace surfaces.
- macOS App Groups for selected desktop tools.

## Choose a Preset

A Preset is a starting point for Terrapod Setup. It proposes concrete
machine-local settings for a machine, and setup lets you review and customize
those settings before the initial apply.

| Preset | Best for | Shape |
| --- | --- | --- |
| `minimal` | Small VPSs, clean shells, and recovery installs | Core shell and runtime baseline only |
| `development` | Machines used for active coding | Optional Editor Stack, Optional Development Workspace, and, on macOS, the Optional AI Tool Stack |
| `workstation` | Personal macOS workstations | Development setup plus every macOS App Group |

Setup writes the concrete machine-local settings after you confirm them. A
Preset is not a permanent mode, so future Preset changes do not silently reshape
an already configured machine.

The `workstation` Preset is available only for the macOS Terminal Profile.

`terrapod configure <Preset>` is the script-friendly Preset configuration
command. It writes concrete settings for exactly one supported Preset, does not
require `gum`, and has no interactive customization. When the config already
holds Terrapod-managed data keys, it asks before overwriting them; pass `--yes`
or set `TERRAPOD_ASSUME_YES=1` to skip that prompt. Scripts and CI have no
terminal to answer on, so `terrapod configure <Preset>` fails there with that
guidance rather than overwriting the existing settings silently. `terrapod
configure <Preset>` is not a plain fallback for Terrapod Setup. Terrapod Setup and
`terrapod configure <Preset>` are intentionally separate. The latter writes
settings without the setup UI. If Terrapod Setup cannot run because `gum` or an
interactive terminal is unavailable, fix the `gum` or
terminal environment and rerun `terrapod setup`.

## What Terrapod Leaves Alone

Terrapod applies this repository's declared dotfiles state. It does not own the whole operating system.

- Broad Homebrew or APT upgrades
- mise-managed tool and runtime upgrades
- Protected OS prerequisites, system runtimes, shared installs, and package-manager state
- Machine-local secrets
- Untracked personal overrides

Terrapod does not run broad Homebrew, APT, or mise upgrades.

## Daily Commands

Use `tpod` as the day-to-day management command after bootstrap.
`terrapod` remains the full command and brand name.

```sh
tpod status
tpod doctor
tpod diff
tpod apply
tpod update
terrapod status
```

`terrapod update` refreshes the Terrapod Source Repository and installed command
through `chezmoi update --exclude scripts`, then hands off to the refreshed
`~/.local/bin/tpod apply`. It does not run broad Homebrew, APT, or mise upgrades.

Direct chezmoi use remains an advanced escape hatch.

```sh
terrapod chezmoi -- cd
terrapod chezmoi -- status
```

`tpod status` is a human-readable snapshot of declared package installation and
primary executable selection. `tpod doctor` is the readiness gate: it exits
non-zero when a declared provider package or canonical executable is missing,
when an enabled command is unavailable on PATH, or when another enabled
requirement or install warning remains unresolved. If another executable is
selected first while the canonical executable exists, Terrapod reports the
actual and canonical paths as an advisory without failing.

## Platform Details

Homebrew is the Modern CLI Provider for the Core Shell Stack on both supported profiles.
mise is the Development Runtime Manager for Bun, Node.js, Python, and uv.
The first-run installer installs `chezmoi` and `gum` through Homebrew before Terrapod Setup.
The shared `Brewfile` declares the 20 mandatory CLI formulae for both profiles.

### macOS

Run the installer on macOS.

```sh
sh -c "$(curl -fsLS https://raw.githubusercontent.com/juty9026/terrapod/main/install.sh)"
```

On macOS, the initial apply also runs setup scripts under `.chezmoiscripts` for the initial terminal environment:

On Apple Silicon, Homebrew installs at `/opt/homebrew`; on Intel Macs, it installs at `/usr/local`.

- Standard-prefix Homebrew and the shared 20-formula `Brewfile` bundle
- Core Shell Stack CLIs such as ripgrep, neovim, zellij, lazygit, GitHub CLI (`gh`), starship, and mise through Homebrew
- GitHub CLI Extension Set (`github/gh-stack`) through `gh extension install`
- Jetendard terminal font from the latest stable GitHub release
- Oh My Zsh, zinit, and SCM Breeze
- Bun, Node.js 24, Python 3.13, and uv/uvx through mise
- pnpm through Node.js Corepack
- Optional AI Tool Stack casks through Homebrew when that stack is enabled
- Claude Code through the Claude Code Installer, the vendor-published script at
  `https://claude.ai/install.sh`, when that stack is enabled
- Grok Build TUI through the official unified installer at
  `https://x.ai/cli/unified/install.sh`, when that stack is enabled

Terrapod installs every TTF in that Jetendard release and verifies the asset digest published by GitHub. Terrapod checks the latest Jetendard release only when its managed font installer source changes or a failed install is retried. It sets only the font-family keys used by Ghostty, Zed buffers and terminals, and Orca terminals. Quit Orca before rerunning `tpod apply` when Jetendard settings are deferred. Terrapod does not uninstall existing JetBrains Mono Nerd Font or D2Coding copies. Restart Ghostty, Zed, or Orca if an existing window still uses a cached font.

Jetendard stays pinned to the release Terrapod installed between installation-source changes and retries. An unchanged, warning-free `tpod apply` does not upgrade it when a newer upstream release appears. Each apply attempts installation at most once when the managed installer source changes, a `jetendard-font` warning remains, or no successful installation record exists. The first apply after migration to this scheduling rule installs once to establish that record. To move to the latest stable release on purpose, run the installer helper yourself:

```sh
~/.local/lib/terrapod/jetendard-font install
```

The helper installs every TTF from the latest stable release, removes the files the previous release owned, and rewrites the manifest that `tpod status` and `tpod doctor` read. Restart Ghostty, Zed, or Orca afterwards. Deleting that manifest is not an upgrade path: nothing reinstalls the font, and both checks report Jetendard as missing until the helper runs.

macOS desktop applications are split into opt-in App Groups controlled by
machine-local data keys. During Homebrew bootstrap, chezmoi renders the
Homebrew packages for selected groups from `Brewfile.macos-desktop-apps.tmpl`
into a temporary Brewfile and installs the bundle.

- `terminal-apps`: Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR.
- `automation`: Hammerspoon, Karabiner-Elements, and Scroll Reverser.
- `launcher`: Raycast and 1Password CLI.
- `monitoring`: iStat Menus.
- `development-apps`: Zed, Orca ADE (`stablyai/orca/orca`), OrbStack, and the Grok Build desktop app.
- `mobile-dev`: Android Studio and Maestro (`mobile-dev-inc/tap/maestro`).
- `browsers`: ego lite.
- `ai-apps`: Claude (`claude`), ChatGPT including Codex (`chatgpt`), Gemini (`google-gemini`), Grok Bot (`grok-bot`), and Claude Duet (`claude-duet`).

On unsupported Macs, Terrapod excludes only Gemini and Claude Duet from the installation bundle and prints the reason; Claude and ChatGPT still install. See [Google’s desktop requirements](https://gemini.google/desktop/) and [Claude Duet’s Mac requirements](https://support.claude.com/en/articles/18942477-install-and-use-claude-duet-for-mac). The legacy `codex-app` cask is deprecated; Terrapod uses [Homebrew’s recommended `chatgpt` replacement](https://formulae.brew.sh/cask/codex-app).

Terrapod installs ego lite and the Grok Build desktop app from their official
macOS DMGs. Each step selects the Mac's architecture and copies the app to
`/Applications` only when it is absent from `/Applications` and
`~/Applications`. Apply installs both apps without opening them or asking for
`sudo`. Each app handles its own updates, and a failed install records a
warning that the next `tpod apply` retries. An existing Aside or Cursor
installation stays on the machine unmanaged.

When installing Orca, Terrapod trusts only the fully-qualified `stablyai/orca/orca` cask, not the entire `stablyai/orca` tap.

Terrapod trusts only the fully-qualified `mobile-dev-inc/tap/maestro` formula, not the entire `mobile-dev-inc/tap` tap. The unrelated homebrew-cask `maestro` is a different product and is never installed.

Terrapod does not install Android SDK components or Xcode. Android Studio's SDK Manager owns the SDK, and Xcode is distributed through the App Store. `JAVA_HOME` resolves to the runtime bundled with Android Studio rather than a separately declared JDK, so the command line and the IDE always agree on a Java version.

The development-apps group also sources the OrbStack shell integration from the managed `.zprofile` when OrbStack is installed. Login shells stay usable when the cask is missing.

Machine-specific Homebrew packages should live outside the tracked `Brewfile`.

### Ubuntu 24.04 VPS

Ubuntu support targets 24.04 LTS only on `x86_64` and `aarch64`. Use one
non-root management user with initial sudo access; Terrapod uses the standard
Homebrew prefix and does not manage a shared multi-user Linuxbrew installation.
We recommend 1 vCPU, 1 GiB RAM, and at least 3 GiB of free disk space before installation;
2 GiB RAM is comfortable. This is not an installer hard gate: below 3 GiB the
installer warns and continues. The VPS profile is read-only by default, so no
GitHub authentication is required for the initial setup. Run the installer.

```sh
sh -c "$(curl -fsLS https://raw.githubusercontent.com/juty9026/terrapod/main/install.sh)"
```

Ubuntu 24.04 installs Homebrew at `/home/linuxbrew/.linuxbrew` for every Preset.
Before Terrapod Setup, APT installs only Ubuntu system and Homebrew bootstrap
prerequisites; Terrapod adds no third-party APT repository. Homebrew then
installs `chezmoi` and `gum`. The installer adds Homebrew and `~/.local/bin` to
`PATH` for bootstrap, and managed zsh sessions restore those paths after reconnecting.

On Ubuntu, the initial apply runs setup scripts for the VPS shell profile:

- APT system and Homebrew bootstrap prerequisites
- Python build dependencies required by the mise-managed Python runtime
- Standard-prefix Homebrew and the shared 20-formula `Brewfile` bundle
- Oh My Zsh, zinit, and SCM Breeze
- Core Shell Stack CLIs such as ripgrep, neovim, zellij, lazygit, GitHub CLI (`gh`), starship, and mise through Homebrew
- GitHub CLI Extension Set (`github/gh-stack`) through `gh extension install`
- Bun, Node.js 24, Python 3.13, and uv/uvx through mise
- pnpm through Node.js Corepack
- Login shell switch to zsh
- Orca (`orca-ide`) from its official `.deb`, only while it is missing
- Grok Bot (`grok-bot`) from its official `.deb`, only while it is missing

The VPS Shell Profile is headless: macOS App Groups and other GUI applications
remain in the optional macOS Desktop App Stack and are never installed on Ubuntu.
Orca and Grok Bot are the exceptions, because Homebrew cannot install them on
Linux. Two final steps, one per app, each read the vendor's release manifest or
package index for the machine's architecture, download the `.deb` it names,
check its digest, and install it with `apt-get` under `sudo`, pulling in the
app's desktop libraries. A step runs only while its package (`orca-ide` or
`grok-bot`) is not installed, so an installed app triggers no download and is
never upgraded or replaced. Orca announces new releases itself and hands you the
`apt` command to install them. Grok Bot's package registers the vendor's APT
repository, so `apt upgrade` updates it. Expect about 700 MB of disk for Orca on
top of the profile floor. A failed install records an `orca-ide` or `grok-bot`
warning that the next `tpod apply` retries. The commands are `orca-ide` and
`grok-bot`. Opt-in systemd user services run Orca headless and Grok Bot under
Xvfb. Host-local configuration selects each service, Orca's port, and Grok
Bot's display. Apply starts stopped services without restarting running apps.
See [Run Orca and Grok Bot headless](docs/headless-services.md) for lingering,
legacy-unit migration, Orca pairing, and temporary VNC sign-in.
The Optional AI Tool Stack is also macOS-only by profile policy. Linux Homebrew installs the
Antigravity CLI and Codex casks, which ship Linux builds. The Claude Code and
Grok Build TUI installers support Linux. Setup does not offer the stack on a VPS,
the `development` Preset writes it disabled there, and `tpod status` and
`tpod doctor` report it as not applicable.
Only configure GitHub authentication on a VPS if write access is needed later.

If the login shell could not be changed automatically, switch it after the first apply and reconnect.

```sh
chsh -s "$(command -v zsh)"
```

Terrapod handles normal management after bootstrap. For an unusual recovery
path, install `chezmoi` manually and initialize
`https://github.com/juty9026/terrapod.git` directly, then review and apply the
result.

### Intentional Upgrades

Homebrew owns shared user-facing CLI tools on both profiles and the Antigravity
CLI and Codex casks on macOS. APT owns only Ubuntu system and bootstrap prerequisites.
mise owns only the Development Runtime Stack.

`tpod apply` restores missing Homebrew packages with
`HOMEBREW_NO_AUTO_UPDATE=1 brew bundle --no-upgrade`; it never performs a
version upgrade or removes an alternate installation. After installation it
checks active command-bearing declarations against their canonical executable
paths and prints selection advisories when another executable is primary.

Use OS package managers directly only when intentionally updating OS-managed packages.

```sh
# macOS
brew update
brew upgrade

# Ubuntu
sudo apt update
sudo apt upgrade
```

Intentional CLI upgrades are explicit Homebrew operations. Upgrade all
Homebrew-managed CLIs with `brew update` and `brew upgrade`, or target only the
AI CLI casks when that is the intended scope.
Claude Code updates itself. Run `grok update` to update the Grok Build TUI.

```sh
brew update
brew upgrade --cask codex antigravity-cli
```

`tpod apply` installs a missing GitHub CLI Extension Set member but never
upgrades or pins one. Upgrade extensions yourself with `gh extension upgrade`.

```sh
gh extension upgrade --all
```

Use mise directly when intentionally updating development runtimes.

```sh
mise outdated
mise upgrade
```

Use `--bump` only when intentionally moving beyond configured major/minor
ranges, such as changing Node.js from the current `24` line to a newer major.

```sh
mise outdated --bump
mise upgrade --bump
```

## Manual Restore

### Raycast

Raycast Store extensions and app state are restored manually from a
`.rayconfig` backup stored in 1Password, rather than tracked directly in this
repo.

1. Enable/install the launcher macOS App Group with `enableMacosAppGroupLauncher`, or otherwise ensure Raycast is installed.
2. Open the 1Password item for the Raycast settings export.
3. Download the latest `.rayconfig` file.
4. Run `Import Settings & Data` in Raycast.
5. Enter the Raycast export passphrase from the same 1Password item.
6. Select the categories to import, usually Store extensions, settings, aliases, hotkeys, quicklinks, and snippets.

When Raycast changes need to be shared across workstations, export a fresh
`.rayconfig` from the primary workstation and update the 1Password item.

## Local Overrides

Machine-local options are configured outside this repo with
`chezmoi edit-config`. Keep only the option names, defaults, and examples here;
do not commit workstation-specific values.

Run `tpod setup` or `terrapod configure <Preset>` first so Terrapod writes a
complete managed setup config. Routine commands treat the setup config as
complete only when `profile` and every Managed Setting key are present,
including disabled keys. When editing manually, change
values in the existing `[data]` section instead of replacing it with a partial
snippet.

Optional stack profiles and macOS App Group settings are disabled by default.

| Key | Default | Purpose |
| --- | --- | --- |
| `profile` | Detected by setup/configure | Records the active Terrapod machine profile. |
| `enableEditorStack` | `false` | Enables the Optional Editor Stack, which manages the rich Neovim configuration. Plain Neovim remains in the Core Shell Stack either way. |
| `enableAiCliTools` | `false` | Installs Antigravity CLI, Claude Code, Codex, and Grok Build TUI on the macOS Terminal Profile. Homebrew casks `antigravity-cli` and `codex` provide Antigravity CLI and Codex. Claude Code and Grok Build TUI use their official installers. The VPS Shell Profile ignores this setting. |
| `enableDevelopmentWorkspace` | `false` | Enables the Optional Development Workspace preset, including the Optional Editor Stack, the Optional AI Tool Stack where it applies, and development-specific Zellij workspace surfaces. |
| `enableMacosAppGroupTerminalApps` | `false` | Installs the terminal-apps macOS App Group: Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR. |
| `enableMacosAppGroupAutomation` | `false` | Installs the automation macOS App Group: Hammerspoon, Karabiner-Elements, and Scroll Reverser. |
| `enableMacosAppGroupLauncher` | `false` | Installs the launcher macOS App Group: Raycast and 1Password CLI. |
| `enableMacosAppGroupMonitoring` | `false` | Installs the monitoring macOS App Group: iStat Menus. |
| `enableMacosAppGroupDevelopmentApps` | `false` | Installs Zed, Orca ADE (`stablyai/orca/orca`), OrbStack, and the Grok Build desktop app through the development-apps macOS App Group. |
| `enableMacosAppGroupMobileDev` | `false` | Installs the mobile-dev macOS App Group: Android Studio and Maestro (`mobile-dev-inc/tap/maestro`). It also sets `ANDROID_HOME` and `JAVA_HOME`. |
| `enableMacosAppGroupBrowsers` | `false` | Installs the browsers macOS App Group: ego lite. |
| `enableMacosAppGroupAiApps` | `false` | Installs the ai-apps macOS App Group: Claude, ChatGPT including Codex, Gemini, Grok Bot, and Claude Duet. Gemini is installed only on Apple Silicon with macOS 15 or later, and Claude Duet only on Apple Silicon with macOS 26 or later. |
| `enableColimaDockerHost` | `false` | Installs Colima on macOS and adds the Docker CLI if missing. Sets `DOCKER_HOST` for the default Colima profile. |

When `enableDevelopmentWorkspace` is `true`, it enables both the Optional Editor Stack and Optional AI Tool Stack
even when `enableEditorStack` or `enableAiCliTools` are recorded as false. On the VPS Shell Profile the Optional
AI Tool Stack stays out of that bundle, because it is a macOS-only stack.

macOS Desktop App Stack installation remains separate from `enableDevelopmentWorkspace`
because desktop casks can affect shared applications outside one user's home directory.

Opting out of an optional stack excludes its files from chezmoi management; it does not remove files already present on a machine.

Existing mise, APT, vendor-installed, and other alternate payloads are not
removed automatically. Terrapod checks only whether active declarations are
installed through their canonical provider and which executable is selected
first. Terrapod does not infer the installer provenance of the selected
executable or suggest an uninstall command.

Files in `~/.config/zsh/path.d` are explicit machine-local PATH overrides. They
remain highest priority. If another executable is selected first, Terrapod
reports the actual and canonical paths as an advisory. Nonstandard Homebrew
prefixes are also advisory; cleanup and PATH changes remain manual.
`~/.local/share/zsh/site-functions` is already on the managed `fpath`, so a
vendor installer that appends it needs no machine-local override.

Terrapod owns only the block between `# >>> Terrapod managed block >>>` and
`# <<< Terrapod managed block <<<` in `~/.zshrc`. Lines a vendor installer adds
before or after the block stay in place, and `tpod apply` and `tpod update` no
longer ask about the file because of them. Edits inside the block are replaced
on the next apply without a prompt, so keep machine-local changes in
`~/.config/zsh/path.d`. The first apply after this change wraps an older
`~/.zshrc` in the markers and keeps lines a vendor appended after its last
managed line, the `wcd` helper.

`enableMacosAppGroupAiApps` is restored as the opt-in ai-apps key. An existing `true` value selects the four-app group on the next `tpod apply`. Existing configs without the key need `tpod setup` or `terrapod configure <Preset>` to become complete. The workstation Preset enables this group; minimal and development leave it disabled. The development-apps group and AI CLI selection remain independent.

### Colima Docker Host Selection

`enableColimaDockerHost` is `false` in every Preset. When you select `development-apps` in `tpod setup`, leave **Colima Docker Host Selection** disabled to use OrbStack for Docker. To use Colima, enable the setting and run `tpod apply`. Apply installs Colima through Homebrew and installs the Docker CLI if it is missing. Run `colima start` to start the runtime, then open a new zsh.

Apply respects an existing `true` value, including when `development-apps` is enabled. To switch back to OrbStack, disable the setting and run `tpod apply`. Open a fresh terminal without an inherited `DOCKER_HOST` and run `docker context use orbstack`. Disabling the setting removes Terrapod's socket selection and leaves installed packages in place.

For configs missing this key, run `tpod setup` or `tpod configure <Preset>`. Configure writes `false`, and the VPS Shell Profile always writes `false`.

When enabled, the managed `.zshenv` exports `DOCKER_HOST`, normally `unix://$HOME/.config/colima/default/docker.sock`. Following [Colima's config location rules](https://github.com/abiosoft/colima/blob/main/docs/FAQ.md#specifying-the-config-location), an existing `COLIMA_HOME` directory wins, followed by an existing `~/.colima`, then the managed `XDG_CONFIG_HOME`. The endpoint stays selected while Colima is stopped.

An already-set `DOCKER_HOST`, including an empty value, is preserved. Machine-local `~/.config/zsh/path.d/*.zsh` overrides still run last; use an explicit `DOCKER_HOST` or one of these overrides for another Colima profile. OrbStack installation and shell integration, Docker contexts, `DOCKER_CONTEXT`, and system socket links stay unchanged. Explicit context options and environment-variable precedence depend on the client and version.

This applies to ordinary non-interactive, interactive, and login zsh and processes inheriting their environment. It does not reconfigure existing parent processes, independently launched GUI/launchd processes, directly started sh, or `zsh -f` sessions that skip user startup files.

### 1Password Service Account Helpers

Both the macOS Terminal Profile and VPS Shell Profile provide `opx` and
`opx-add` in interactive zsh, independently of optional stacks and macOS App
Groups. Apply Terrapod and start a new shell to load them.

```sh
opx-add work                  # Paste a token with terminal echo disabled
opx work vault list
opx work item get "Example" --format=json
```

Names must match `[A-Za-z0-9][A-Za-z0-9_-]*`. `opx-add <name>` takes exactly
one name and asks for explicit confirmation before replacing a registration.
Declining, empty or interrupted input, and failed saves preserve the previous
token. Registration does not require `op` to be installed.

Tokens belong to each machine: register them separately on each one. They
remain unmanaged at `~/.config/op/sa/<name>`, with directory mode `700` and
file mode `600`; existing registrations at this location work without
conversion. Keep tokens out of the repository, setup data, and shell startup
files. Terrapod manages only the helper definitions in
`~/.config/zsh/1password-service-accounts.zsh` and their `.zshrc` loader.

`opx <name> <op arguments...>` selects the token for that invocation alone,
preserves the parent shell's authentication environment, and forwards the
CLI's arguments, stdin, stdout, stderr, and exit status. Missing, unreadable,
empty, or symlinked token files fail before execution with registration
guidance. Loading the helpers does not read tokens or run `op`.

1Password CLI installation still belongs to the launcher macOS App Group.
These helpers do not enable launcher or add an Ubuntu installer. Install the
CLI separately on machines where Terrapod does not provide it. A missing `op`
is reported when invoking `opx`, without affecting shell startup.

If you previously appended your own `opx` and `opx-add` definitions to
`~/.zshrc`, back it up first:

```sh
cp -p ~/.zshrc ~/.zshrc.before-opx-migration."$(date +%Y%m%d%H%M%S)"
```

Remove only those old function definitions, preserving unrelated local edits
and all token files. Review `tpod diff`, then run `tpod apply` and resolve any
normal chezmoi conflicts while retaining your other changes. Start a new
shell afterwards. Routine updates do not rewrite local snippets or
force-overwrite modified startup files.

### Zellij shortcuts

Terrapod-managed `.zshrc` exposes these Zellij helpers:

- `zja [session]`: attaches to a Zellij session. When `session` is omitted, it defaults to the current directory name.
- `zdac [session]`: attaches to or creates a dev-layout Zellij session. It is available when `enableDevelopmentWorkspace` is true, and defaults to the current directory name when `session` is omitted.

### Optional stack profile examples

The examples below show values to keep or change inside an existing complete
`[data]` section. They are not standalone config files.

Minimal VPS:

```toml
profile = "vps-shell"
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = false
enableMacosAppGroupTerminalApps = false
enableMacosAppGroupAutomation = false
enableMacosAppGroupLauncher = false
enableMacosAppGroupMonitoring = false
enableMacosAppGroupDevelopmentApps = false
enableMacosAppGroupMobileDev = false
enableMacosAppGroupBrowsers = false
enableMacosAppGroupAiApps = false
enableColimaDockerHost = false
```

Editor-only machine:

```toml
enableEditorStack = true
```

AI-only machine (macOS Terminal Profile only):

```toml
enableAiCliTools = true
```

Full development workspace machine:

```toml
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = true
```

## Git Configuration

Git settings live in three files. Terrapod manages shared settings in
`~/.config/git/config`. It creates `~/.gitconfig` when missing, seeded with a
comment pointing back at the shared file and an `[include]` of
`~/.gitconfig.local`, then leaves its contents user-managed from then on:
put your identity and signing settings there. `~/.gitconfig.local` is never
created or managed by Terrapod; create it yourself for settings that belong
to one machine only, such as a different signing program or SSH command.
Configure your identity after installation.

```sh
git config set --global user.name "Your Name"
git config set --global user.email "you@example.com"
```

SSH commit signing is optional. To enable it with your own public key:

```sh
git config set --global gpg.format ssh
git config set --global user.signingKey "ssh-ed25519 YOUR_PUBLIC_KEY"
git config set --global commit.gpgSign true
```

Terrapod also manages shared GitHub CLI settings in `~/.config/gh/config.yml`,
setting `git_protocol: ssh` and the `co` alias for `pr checkout`. GitHub CLI
authentication (`~/.config/gh/hosts.yml`) stays machine-local; Terrapod never
manages or touches it.

## Repository Conventions

- `dot_`: dotfiles in the home directory
- `private_`: files that need private permissions
- `executable_`: files that need the executable bit
- `.tmpl`: templates for machine-specific values or secret injection

Do not use templates for static configuration.

Do not commit secrets, tokens, or private keys.
