#!/bin/sh
set -eu

repo_root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
. "$repo_root/tests/lib/harness.sh"
readme="$repo_root/README.md"
reader="$repo_root/dot_local/lib/terrapod/config-toml.sh"

assert_key_row_contains() {
  key="$1"
  needle="$2"
  message="$3"

  if ! awk -v key="$key" -v needle="$needle" 'index($0, key) && index($0, needle) { found=1 } END { exit found ? 0 : 1 }' "$readme"; then
    fail "$message"
  fi

  pass "$message"
}

assert_ubuntu_setup_not_contains() {
  needle="$1"
  message="$2"

  if awk '
    /^### Ubuntu 24.04 VPS$/ { in_ubuntu = 1; next }
    /^### Intentional Upgrades$/ { in_ubuntu = 0 }
    in_ubuntu { print }
  ' "$readme" | grep -F "$needle" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_ubuntu_setup_contains() {
  needle="$1"
  message="$2"

  if ! awk '
    /^### Ubuntu 24.04 VPS$/ { in_ubuntu = 1; next }
    /^### Intentional Upgrades$/ { in_ubuntu = 0 }
    in_ubuntu { print }
  ' "$readme" | grep -F "$needle" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_raycast_restore_contains() {
  needle="$1"
  message="$2"

  if ! awk '
    /^### Raycast$/ { in_raycast = 1; next }
    /^## Local Overrides$/ { in_raycast = 0 }
    in_raycast { print }
  ' "$readme" | grep -F "$needle" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

# Derived from the shared reader: a new managed key must reach the Minimal
# VPS example, because routine commands call a config complete only when every
# managed key is present, including disabled ones.
managed_setup_keys="$(
  /bin/sh -c '. "$1"; managed_setup_keys' sh "$reader"
)"

printf '%s\n' "$managed_setup_keys" | grep -Fx profile >/dev/null ||
  fail "managed setup key list is readable from the managed-config reader"
pass "managed setup key list is readable from the managed-config reader"

minimal_vps_example() {
  awk '
    /^Minimal VPS:$/ { pending = 1; next }
    pending && /^```toml$/ { in_fence = 1; pending = 0; next }
    in_fence && /^```$/ { exit }
    in_fence { print }
  ' "$1"
}

assert_minimal_vps_is_complete() {
  file="$1"
  label="$2"

  example="$(minimal_vps_example "$file")"
  [ -n "$example" ] || fail "$label has a Minimal VPS toml example"

  for managed_key in $managed_setup_keys; do
    printf '%s\n' "$example" | grep -E "^$managed_key = " >/dev/null ||
      fail "$label Minimal VPS example sets every managed setup key (missing: $managed_key)"
  done
  pass "$label Minimal VPS example sets every managed setup key"

  # A for loop, not a "| while read" pipeline: fail exits, and in a pipeline
  # subshell that exit would not stop the suite.
  for example_key in $(printf '%s\n' "$example" | sed -n 's/^\([A-Za-z0-9_]*\) = .*/\1/p'); do
    printf '%s\n' "$managed_setup_keys" | grep -Fx "$example_key" >/dev/null ||
      fail "$label Minimal VPS example sets only managed setup keys (unexpected: $example_key)"
  done
  pass "$label Minimal VPS example sets only managed setup keys"
}

assert_minimal_vps_is_complete "$readme" "README.md"

assert_file_contains "$readme" '| `enableEditorStack` | `false` |' \
  "README documents enableEditorStack default"
assert_file_contains "$readme" '| `enableAiCliTools` | `false` |' \
  "README documents enableAiCliTools default"
assert_key_row_contains '`enableAiCliTools`' 'Antigravity CLI, Claude Code, Codex, and Grok Build TUI' \
  "README documents the Optional AI Tool Stack membership"
assert_key_row_contains '`enableAiCliTools`' 'Homebrew casks `antigravity-cli` and `codex`' \
  "README documents Homebrew-owned Optional AI Tool Stack members"
assert_key_row_contains '`enableAiCliTools`' 'Claude Code and Grok Build TUI use their official installers' \
  "README documents the vendor-installed Optional AI Tool Stack members"
assert_file_contains "$readme" '| `enableDevelopmentWorkspace` | `false` |' \
  "README documents enableDevelopmentWorkspace default"
assert_file_contains "$readme" '| `profile` |' \
  "README documents profile as a managed setup config key"
assert_file_not_contains "$readme" 'enableMacosDesktopApps' \
  "README does not document legacy enableMacosDesktopApps option"

for key in \
  enableMacosAppGroupTerminalApps \
  enableMacosAppGroupAutomation \
  enableMacosAppGroupLauncher \
  enableMacosAppGroupMonitoring \
  enableMacosAppGroupDevelopmentApps \
  enableMacosAppGroupMobileDev \
  enableMacosAppGroupBrowsers
do
  assert_file_contains "$readme" "\`$key\`" "README documents $key option"
  if ! awk -F '|' -v key="\`$key\`" '$0 ~ key { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $3); if ($3 == "`false`") found=1 } END { exit found ? 0 : 1 }' "$readme"; then
    fail "README documents $key default"
  fi
  pass "README documents $key default"
done

assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'terminal-apps' \
  "README documents terminal-apps group on its option row"
assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'Ghostty' \
  "README documents Ghostty on the terminal-apps option row"
assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'D2Coding' \
  "README documents D2Coding on the terminal-apps option row"
assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'Hack Nerd Font' \
  "README documents Hack Nerd Font on the terminal-apps option row"
assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'JetBrains Mono Nerd Font' \
  "README documents JetBrains Mono Nerd Font on the terminal-apps option row"
assert_key_row_contains '`enableMacosAppGroupTerminalApps`' 'Noto Sans CJK KR' \
  "README documents Noto Sans CJK KR on the terminal-apps option row"
assert_file_not_contains "$readme" 'cmux' \
  "README no longer documents cmux as part of the macOS Desktop App Stack"
assert_key_row_contains '`enableMacosAppGroupAutomation`' 'automation' \
  "README documents automation group on its option row"
assert_key_row_contains '`enableMacosAppGroupAutomation`' 'Hammerspoon' \
  "README documents Hammerspoon on the automation option row"
assert_key_row_contains '`enableMacosAppGroupAutomation`' 'Karabiner-Elements' \
  "README documents Karabiner-Elements on the automation option row"
assert_key_row_contains '`enableMacosAppGroupAutomation`' 'Scroll Reverser' \
  "README documents Scroll Reverser on the automation option row"
assert_key_row_contains '`enableMacosAppGroupLauncher`' 'launcher' \
  "README documents launcher group on its option row"
assert_key_row_contains '`enableMacosAppGroupLauncher`' 'Raycast' \
  "README documents Raycast on the launcher option row"
assert_key_row_contains '`enableMacosAppGroupLauncher`' '1Password CLI' \
  "README documents 1Password CLI on the launcher option row"
assert_key_row_contains '`enableMacosAppGroupMonitoring`' 'monitoring' \
  "README documents monitoring group on its option row"
assert_key_row_contains '`enableMacosAppGroupMonitoring`' 'iStat Menus' \
  "README documents iStat Menus on the monitoring option row"
assert_key_row_contains '`enableMacosAppGroupDevelopmentApps`' 'development-apps' \
  "README documents development-apps group on its option row"
assert_key_row_contains '`enableMacosAppGroupDevelopmentApps`' 'Zed, Orca ADE' \
  "README documents Zed and Orca ADE on the development-apps option row"
assert_key_row_contains '`enableMacosAppGroupDevelopmentApps`' 'OrbStack' \
  "README documents OrbStack on the development-apps option row"
assert_key_row_contains '`enableMacosAppGroupDevelopmentApps`' 'stablyai/orca/orca' \
  "README documents Orca's fully-qualified cask source"
assert_file_contains "$readme" 'When installing Orca, Terrapod trusts only the fully-qualified `stablyai/orca/orca` cask, not the entire `stablyai/orca` tap.' \
  "README documents Orca's cask-specific trust boundary"

assert_key_row_contains '`enableMacosAppGroupMobileDev`' 'mobile-dev' \
  "README documents mobile-dev group on its option row"
assert_key_row_contains '`enableMacosAppGroupDevelopmentApps`' 'the Grok Build desktop app' \
  "README documents Grok Build in the development-apps group"
assert_key_row_contains '`enableMacosAppGroupMobileDev`' 'Android Studio' \
  "README documents Android Studio on the mobile-dev option row"
assert_key_row_contains '`enableMacosAppGroupMobileDev`' 'mobile-dev-inc/tap/maestro' \
  "README documents Maestro's fully-qualified formula source"
assert_key_row_contains '`enableMacosAppGroupBrowsers`' 'browsers' \
  "README documents browsers group on its option row"
assert_key_row_contains '`enableMacosAppGroupBrowsers`' 'ego lite and Google Chrome' \
  "README documents ego lite and Google Chrome on the browsers option row"
assert_file_contains "$readme" 'Terrapod does not install Android SDK components or Xcode. Android Studio'"'"'s SDK Manager owns the SDK, and Xcode is distributed through the App Store.' \
  "README documents the mobile development scope boundary"

assert_file_contains "$readme" 'The development-apps group also sources the OrbStack shell integration from the managed `.zprofile` when OrbStack is installed.' \
  "README documents where the OrbStack shell integration comes from"

assert_file_contains "$readme" 'Optional stack profiles and macOS App Group settings are disabled by default.' \
  "README states optional stack profiles and App Groups are disabled by default"
assert_file_contains "$readme" 'complete managed setup config' \
  "README explains local overrides must keep a complete managed setup config"
assert_file_contains "$readme" 'not standalone config files' \
  "README marks optional stack examples as fragments instead of standalone configs"
assert_file_not_contains "$readme" 'false or omitted' \
  "README no longer suggests omitted managed setup keys are valid routine-command config"
assert_file_contains "$readme" 'Terrapod is a small landing pod for your machines' \
  "README opens with the Terrapod product promise"
assert_file_contains "$readme" 'Under the hood, Terrapod uses chezmoi as the apply engine' \
  "README keeps chezmoi visible as underlying machinery"
assert_file_contains "$readme" '## Quick Start' \
  "README leads with a Quick Start section"
assert_file_contains "$readme" '## What Terrapod Carries' \
  "README summarizes Terrapod's carried domain concepts"
assert_file_contains "$readme" '## Choose a Preset' \
  "README uses the canonical Preset section title"
assert_file_contains "$readme" 'Terrapod Setup requires `gum` (the Bootstrap UI Dependency)' \
  "README documents Bootstrap UI Dependency requirement for setup"
assert_file_contains "$readme" '`terrapod configure <Preset>` is the script-friendly Preset configuration' \
  "README documents script-friendly Preset configuration"
assert_file_contains "$readme" 'It writes concrete settings for exactly one supported Preset' \
  "README documents configure writes concrete settings for one Preset"
assert_file_contains "$readme" 'require `gum`, and has no interactive customization.' \
  "README documents configure as no-gum and non-interactive"
assert_file_contains "$readme" 'There is no plain text fallback.' \
  "README documents plain text fallback is intentionally disabled"
assert_file_contains "$readme" '`terrapod configure <Preset>` are intentionally separate.' \
  "README documents setup and configure are intentionally separate"
assert_file_contains "$readme" '`terrapod configure <Preset>` are intentionally separate. The latter writes' \
  "README documents setup and configure are intentionally separate"
assert_file_contains "$readme" 'settings without the setup UI. If Terrapod Setup cannot run because `gum` or an' \
  "README documents configure is script-friendly and setup UI is intentionally separate"
assert_file_contains "$readme" '<Preset>` is not a plain fallback for Terrapod Setup.' \
  "README states configure is not a Setup fallback"
assert_file_contains "$readme" 'terminal environment and rerun `terrapod setup`.' \
  "README documents missing-gum Setup recovery guidance"
assert_file_contains "$readme" 'Homebrew is the Modern CLI Provider for the Core Shell Stack on both supported profiles.' \
  "README names Homebrew as the cross-profile Modern CLI Provider"
assert_file_contains "$readme" 'mise is the Development Runtime Manager for Bun, Node.js, Python, and uv.' \
  "README limits mise to development runtimes"
assert_file_contains "$readme" 'On Apple Silicon, Homebrew installs at `/opt/homebrew`; on Intel Macs, it installs at `/usr/local`.' \
  "README documents macOS architecture-to-prefix mapping"
assert_file_contains "$readme" 'Ubuntu 24.04 installs Homebrew at `/home/linuxbrew/.linuxbrew` for every Preset.' \
  "README documents mandatory Linuxbrew"
assert_file_contains "$readme" 'The first-run installer installs `chezmoi` and `gum` through Homebrew before Terrapod Setup.' \
  "README documents cross-profile Setup bootstrap"
assert_file_contains "$readme" '1 vCPU, 1 GiB RAM, and at least 3 GiB of free disk space before installation' \
  "README documents the recommended VPS floor"
assert_file_contains "$readme" '`x86_64` and `aarch64`' \
  "README documents supported Ubuntu architectures"
assert_file_not_contains "$readme" 'get.chezmoi.io' \
  "README removes the standalone chezmoi installer"
assert_file_not_contains "$readme" 'Charm APT' \
  "README removes the Charm APT trust boundary"
assert_file_not_contains "$readme" 'mise from the official mise APT repository' \
  "README removes mise APT ownership"
assert_file_contains "$readme" 'HOMEBREW_NO_AUTO_UPDATE=1 brew bundle --no-upgrade' \
  "README documents restore-only apply semantics"
assert_file_contains "$readme" 'Existing mise, APT, vendor-installed, and other alternate payloads are not' \
  "README documents non-destructive package source handling"
assert_file_contains "$readme" 'Terrapod does not infer the installer provenance of the selected' \
  "README documents provenance-neutral executable guidance"
assert_file_not_contains "$readme" 'Proceed with removing these legacy package installations? [y/N]' \
  "README removes the package migration confirmation"
assert_file_contains "$readme" '## What Terrapod Leaves Alone' \
  "README documents product boundaries near the top"
assert_file_contains "$readme" '## Daily Commands' \
  "README uses a product-friendly daily command section"
assert_file_contains "$readme" '## Platform Details' \
  "README moves platform inventory into platform details"
assert_ubuntu_setup_contains 'GitHub CLI (`gh`)' \
  "README documents gh as part of the Ubuntu Core Shell Stack"
assert_ubuntu_setup_not_contains 'Optional AI Tool Stack casks through Homebrew' \
  "README does not promise Optional AI Tool Stack casks on Ubuntu"
assert_ubuntu_setup_contains 'The Optional AI Tool Stack is also macOS-only' \
  "README explains the Optional AI Tool Stack is macOS-only"
assert_ubuntu_setup_contains 'The Optional AI Tool Stack is also macOS-only by profile policy' \
  "README attributes the stack's macOS scope to profile policy"
assert_file_not_contains "$readme" 'Homebrew on Linux does not install' \
  "README does not claim Linux Homebrew cannot install casks"
assert_key_row_contains '`enableAiCliTools`' 'The VPS Shell Profile ignores this setting' \
  "README documents that enableAiCliTools is ignored on the VPS Shell Profile"
assert_file_contains "$readme" 'When `enableDevelopmentWorkspace` is `true`' \
  "README documents enableDevelopmentWorkspace behavior"
assert_file_contains "$readme" 'Optional Editor Stack and Optional AI Tool Stack' \
  "README documents development workspace included stacks"
assert_file_contains "$readme" 'macOS Desktop App Stack' \
  "README documents macOS Desktop App Stack"
assert_file_not_contains "$readme" 'Terminal font casks' \
  "README no longer documents terminal font casks"
assert_file_contains "$readme" 'Jetendard terminal font from the latest stable GitHub release' \
  "README documents the Jetendard release source"
assert_file_contains "$readme" 'Terrapod checks the latest Jetendard release only when its managed font installer source changes or a failed install is retried.' \
  "README documents the Jetendard release-check trigger"
assert_file_contains "$readme" 'Terrapod installs every TTF in that Jetendard release and verifies the asset digest published by GitHub.' \
  "README directly documents every-TTF installation and digest verification"
assert_file_contains "$readme" 'It sets only the font-family keys used by Ghostty, Zed buffers and terminals, and Orca terminals.' \
  "README directly documents the app-key-only settings scope"
assert_file_contains "$readme" 'Restart Ghostty, Zed, or Orca if an existing window still uses a cached font.' \
  "README directly documents cached-font restart guidance"
assert_file_contains "$readme" 'Terrapod does not uninstall existing JetBrains Mono Nerd Font or D2Coding copies.' \
  "README documents non-destructive legacy font migration"
assert_file_contains "$readme" 'Quit Orca before rerunning `tpod apply` when Jetendard settings are deferred.' \
  "README documents Orca font-setting recovery"
assert_file_contains "$readme" 'Jetendard stays pinned to the release Terrapod installed between installation-source changes and retries.' \
  "README documents that Jetendard is pinned between installation-source changes and retries"
assert_file_contains "$readme" '~/.local/lib/terrapod/jetendard-font install' \
  "README documents the manual Jetendard upgrade command"
assert_file_contains "$readme" 'Deleting that manifest is not an upgrade path' \
  "README rules out manifest removal as an upgrade path"
assert_file_contains "$readme" 'separate from `enableDevelopmentWorkspace`' \
  "README documents macOS Desktop App Stack separation from enableDevelopmentWorkspace"
assert_file_contains "$readme" 'casks can affect shared applications' \
  "README documents why macOS Desktop App Stack remains separate"
assert_file_contains "$readme" '`terrapod update` refreshes the Terrapod Source Repository and installed command' \
  "README documents Terrapod update source refresh"
assert_file_contains "$readme" 'then hands off to the refreshed' \
  "README documents refreshed tpod apply handoff"
assert_file_contains "$readme" 'Terrapod does not run broad Homebrew, APT, or mise upgrades.' \
  "README states Terrapod does not run broad package or tool upgrades"
assert_file_contains "$readme" 'Use OS package managers directly only when intentionally updating OS-managed packages.' \
  "README keeps OS package upgrades outside Terrapod"
assert_file_contains "$readme" 'Use mise directly when intentionally updating development runtimes.' \
  "README keeps Development Runtime Manager upgrades outside Terrapod"
assert_raycast_restore_contains '`enableMacosAppGroupLauncher`' \
  "README Raycast restore procedure mentions launcher App Group"
assert_file_contains "$readme" 'Opting out of an optional stack excludes its files from chezmoi management; it does not remove files already present on a machine.' \
  "README documents non-destructive optional stack opt-out"
assert_file_contains "$readme" 'brew upgrade --cask codex antigravity-cli' \
  "README documents targeted AI CLI upgrades"
assert_file_contains "$readme" 'Claude Code updates itself.' \
  "README documents who owns Claude Code freshness"
assert_file_contains "$readme" 'Run `grok update` to update the Grok Build TUI.' \
  "README documents the vendor command for Grok Build TUI upgrades"
assert_file_contains "$readme" '`enableMacosAppGroupAiApps` is restored as the opt-in ai-apps key.' \
  "README documents restored ai-apps key behavior"
assert_file_contains "$readme" 'If another executable is selected first, Terrapod' \
  "README documents primary executable advisories"

assert_file_contains "$readme" 'Minimal VPS' \
  "README includes a minimal VPS example"
assert_file_contains "$readme" 'Editor-only machine' \
  "README includes an editor-only example"
assert_file_contains "$readme" 'AI-only machine' \
  "README includes an AI-only example"
assert_file_contains "$readme" 'Full development workspace machine' \
  "README includes a full development workspace example"
