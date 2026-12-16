#!/bin/sh
set -eu

repo_root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
. "$repo_root/tests/lib/harness.sh"
. "$repo_root/tests/lib/managed-config-fixtures.sh"
. "$repo_root/tests/lib/test-support.sh"
make_tmp_dir

# PATH is later pointed at a stub bin directory whose uname always reports
# Darwin, so the real host has to be recorded before that happens.
host_os="$(uname -s)"

write_linux_uname_stub() {
  write_uname_stub "$1" Linux x86_64
}

write_old_gum_stub() {
  path="$1"

  cat >"$path" <<'SH'
#!/bin/sh
set -eu

log_file="${TERRAPOD_GUM_LOG:?}"

printf '%s' "gum args:" >>"$log_file"
for arg do
  printf '%s' " $arg" >>"$log_file"
done
printf '\n' >>"$log_file"

if [ "${1:-}" = "--version" ]; then
  printf '%s\n' "gum version 0.14.0"
  exit 0
fi

if [ "${1:-}" = "choose" ] && [ "${2:-}" = "--help" ]; then
  printf '%s\n' "Usage: gum choose [<options> ...] [flags]"
  printf '%s\n' "      --header=\"Choose:\""
  exit 0
fi

case "${1:-}" in
  choose)
    printf '%s\n' "unknown flag: --label-delimiter" >&2
    exit 2
    ;;
  style)
    shift
    for arg do
      case "$arg" in
        --*)
          ;;
        *)
          printf '%s\n' "$arg"
          ;;
      esac
    done
    ;;
  *)
    printf '%s\n' "unexpected old gum command: ${1:-}" >&2
    exit 2
    ;;
esac
SH

  chmod +x "$path"
}

run_setup_in_pty() {
  profile="$1"
  term="$2"
  home_dir="$3"
  xdg_config_home="$4"
  command_text="env TERM=$(shell_quote "$term") TERRAPOD_PROFILE=$(shell_quote "$profile") TERRAPOD_CHEZMOI_CONFIG= HOME=$(shell_quote "$home_dir") XDG_CONFIG_HOME=$(shell_quote "$xdg_config_home") sh $(shell_quote "$terrapod") setup"
  run_in_pty "$command_text"
}


run_command_in_pty() {
  term="$1"
  no_color_mode="$2"
  shift 2

  command_text="TERM=$(shell_quote "$term"); export TERM; TERRAPOD_PROFILE=macos-terminal; export TERRAPOD_PROFILE"
  case "$no_color_mode" in
    unset)
      command_text="$command_text; unset NO_COLOR"
      ;;
    empty)
      command_text="$command_text; NO_COLOR=; export NO_COLOR"
      ;;
    set)
      command_text="$command_text; NO_COLOR=1; export NO_COLOR"
      ;;
    *)
      fail "unknown NO_COLOR mode: $no_color_mode"
      ;;
  esac

  command_text="$command_text;"
  for arg do
    command_text="$command_text $(shell_quote "$arg")"
  done

  run_in_pty "$command_text"
}

assert_failure() {
  actual="$1"
  message="$2"

  if [ "$actual" -eq 0 ]; then
    fail "$message"
  fi

  pass "$message"
}

assert_no_ansi_escape() {
  haystack="$1"
  message="$2"
  escape_char="$(printf '\033')"

  if printf '%s\n' "$haystack" | grep -F "$escape_char" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_has_ansi_escape() {
  haystack="$1"
  message="$2"
  escape_char="$(printf '\033')"

  if ! printf '%s\n' "$haystack" | grep -F "$escape_char" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_not_contains_ansi_before() {
  haystack="$1"
  text="$2"
  message="$3"
  escape_char="$(printf '\033')"

  if printf '%s\n' "$haystack" | grep -F "$escape_char$text" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_not_contains_ansi_after() {
  haystack="$1"
  text="$2"
  message="$3"
  escape_char="$(printf '\033')"

  if printf '%s\n' "$haystack" | grep -F "$text$escape_char" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_not_contains_colored_phrase() {
  haystack="$1"
  text="$2"
  message="$3"

  if printf '%s\n' "$haystack" | grep -F "m$text" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_no_rich_setup_emoji() {
  haystack="$1"
  message="$2"

  if printf '%s\n' "$haystack" | grep -E '🌱|✨|▸' >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_no_routine_emoji() {
  haystack="$1"
  message="$2"

  if printf '%s\n' "$haystack" | grep -E '🌱|✨|▸|✅|⚠|❌|🚀|🔴|🟢|🟡' >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

assert_line() {
  haystack="$1"
  expected_line="$2"
  message="$3"

  if ! printf '%s\n' "$haystack" | grep -Fx "$expected_line" >/dev/null; then
    fail "$message"
  fi

  pass "$message"
}

macos_app_group_labels() {
  printf '%s\n' "$1" |
    awk '
      /^ *macOS App Groups:/ {
        in_group = 1
        next
      }

      in_group {
        line = $0
        sub(/^ +/, "", line)
        if (line !~ /^[A-Za-z][A-Za-z0-9-]* +: /) {
          exit
        }
        sub(/ +:.*$/, "", line)
        print line
      }
    '
}

assert_first_occurrence_before() {
  haystack="$1"
  earlier="$2"
  later="$3"
  message="$4"

  earlier_line="$(
    printf '%s\n' "$haystack" |
      awk -v needle="$earlier" 'index($0, needle) { print NR; exit }'
  )"
  later_line="$(
    printf '%s\n' "$haystack" |
      awk -v needle="$later" 'index($0, needle) { print NR; exit }'
  )"

  if [ -z "$earlier_line" ] || [ -z "$later_line" ] || [ "$earlier_line" -ge "$later_line" ]; then
    fail "$message"
  fi

  pass "$message"
}

run_terrapod_setup_command() {
  profile="$1"
  responses_file="$2"
  home_dir="$3"
  xdg_config_home="$4"
  output_file="$5"
  gum_log="$6"

  TERRAPOD_GUM_RESPONSES="$responses_file" TERRAPOD_GUM_LOG="$gum_log" \
    PATH="$tmp_dir/bin:/usr/bin:/bin" \
    run_setup_in_pty "$profile" xterm "$home_dir" "$xdg_config_home" >"$output_file" 2>&1
}

assert_call_args() {
  call_file="$1"
  message="$2"
  shift 2

  expected_file="$tmp_dir/expected.args"
  : >"$expected_file"

  for arg do
    printf '%s\n' "$arg" >>"$expected_file"
  done

  if ! cmp -s "$expected_file" "$call_file"; then
    printf '%s\n' "expected args:" >&2
    sed 's/^/  /' "$expected_file" >&2
    printf '%s\n' "actual args:" >&2
    sed 's/^/  /' "$call_file" >&2
    fail "$message"
  fi

  pass "$message"
}

write_success_stub() {
  name="$1"
  write_stub "$tmp_dir/bin/$name" \
    'exit 0'
}

write_failing_command_stub() {
  path="$1"
  call_file="$2"
  write_stub "$path" \
    'printf "%s\n" "$0 $*" >>"'"$call_file"'"' \
    'exit 90'
}

write_os_release() {
  path="$1"
  id="$2"
  version_id="$3"
  pretty_name="$4"

  cat >"$path" <<EOF
ID=$id
VERSION_ID="$version_id"
PRETTY_NAME="$pretty_name"
EOF
}

copy_desktop_apply_source_fixture() {
  source_dir="$1"
  fixture_brew_bin="$2"
  fixture_prefix="${fixture_brew_bin%/bin/brew}"

  # Keep this fixture minimal so real chezmoi apply only runs the Homebrew path under test.
  # The provider is the only production source replaced; templates and consumers are copied
  # unchanged and derive every tool path from this prefix.
  mkdir -p \
    "$source_dir/.chezmoiscripts" \
    "$source_dir/dot_local/bin" \
    "$source_dir/dot_local/lib/terrapod"

  cp "$repo_root/Brewfile" "$source_dir/Brewfile"
  cp "$repo_root/Brewfile.macos-desktop-apps.tmpl" "$source_dir/Brewfile.macos-desktop-apps.tmpl"
  cp -R "$repo_root/.chezmoitemplates" "$source_dir/.chezmoitemplates"
  cp "$repo_root/.chezmoiscripts/run_before_10-reconcile-homebrew.sh.tmpl" \
    "$source_dir/.chezmoiscripts/run_before_10-reconcile-homebrew.sh.tmpl"
  cp "$terrapod" "$source_dir/dot_local/bin/executable_terrapod"
  cp "$tpod_source" "$source_dir/dot_local/bin/symlink_tpod"
  cp "$repo_root/dot_local/lib/terrapod/config-toml.sh" "$source_dir/dot_local/lib/terrapod/config-toml.sh"
  cp "$repo_root/dot_local/lib/terrapod/homebrew-install.sh" "$source_dir/dot_local/lib/terrapod/homebrew-install.sh"
  cp "$repo_root/dot_local/lib/terrapod/homebrew-bundle.sh" "$source_dir/dot_local/lib/terrapod/homebrew-bundle.sh"
  cp "$repo_root/dot_local/lib/terrapod/homebrew-paths.sh" "$source_dir/dot_local/lib/terrapod/homebrew-paths.sh"
  printf '%s\n' \
    '#!/bin/sh' \
    'TERRAPOD_HOMEBREW_PREFIX_LOADED=1' \
    'terrapod_standard_homebrew_prefix_for_os() {' \
    "  printf '%s\\n' '$fixture_prefix'" \
    '}' \
    >"$source_dir/dot_local/lib/terrapod/homebrew-prefix.sh"
  cp "$install_warnings_lib" "$source_dir/dot_local/lib/terrapod/install-warnings.sh"
  cp "$repo_root/dot_local/lib/terrapod/install-warning-script.sh" \
    "$source_dir/dot_local/lib/terrapod/install-warning-script.sh"
}

write_desktop_apply_config() {
  config_file="$1"
  source_dir="$2"
  dest_dir="$3"
  terminal_apps="$4"
  launcher="$5"

  {
    cat <<EOF
sourceDir = "$source_dir"
destDir = "$dest_dir"

EOF
    render_complete_config macos-terminal "enableMacosAppGroupTerminalApps=$terminal_apps" "enableMacosAppGroupLauncher=$launcher"
  } >"$config_file"
}

status_doctor_path() {
  name="$1"
  shift

  isolated_path="$tmp_dir/status-doctor-path-$name"
  rm -rf "$isolated_path"
  mkdir -p "$isolated_path"

  awk_path="$(command -v awk 2>/dev/null || true)"
  if [ -z "$awk_path" ]; then
    fail "status/doctor tests require awk"
  fi
  ln -s "$awk_path" "$isolated_path/awk"

  for command_name do
    if [ "$command_name" = brew ]; then
      write_stub "$isolated_path/$command_name" \
        'if [ "${1:-}" = "--prefix" ]; then printf "%s\n" "${0%/*}"; fi' \
        'exit 0'
    else
      write_stub "$isolated_path/$command_name" \
        'exit 0'
    fi
  done

  printf '%s\n' "$isolated_path"
}

homebrew_owned_status_doctor_path() {
  name="$1"
  prefix="$2"
  shift 2

  target_path="$tmp_dir/homebrew-owned-targets-$name"
  owned_path="$prefix/bin-$name"
  rm -rf "$target_path" "$owned_path"
  mkdir -p "$target_path" "$owned_path"

  for command_name in bat btop chezmoi dust duf fastfetch fd fzf gh git delta gum lazygit lsd mise nvim rg starship zellij zoxide; do
    write_stub "$target_path/$command_name" 'exit 0'
    ln -s "$target_path/$command_name" "$owned_path/$command_name"
  done

  for command_name do
    write_stub "$target_path/$command_name" 'exit 0'
    ln -s "$target_path/$command_name" "$owned_path/$command_name"
  done

  awk_path="$(command -v awk 2>/dev/null || true)"
  if [ -z "$awk_path" ]; then
    fail "Homebrew ownership tests require awk"
  fi
  ln -s "$awk_path" "$owned_path/awk"
  write_linux_uname_stub "$target_path/uname"
  ln -s "$target_path/uname" "$owned_path/uname"
  write_stub "$target_path/brew" \
    'if [ "${1:-}" = "--prefix" ]; then printf "%s\n" "'"$prefix"'"; fi' \
    'exit 0'
  ln -s "$target_path/brew" "$owned_path/brew"

  printf '%s\n' "$owned_path"
}

# The rendered command reads the production tool-path library and a sibling
# prefix provider, so the fixture reproduces the deployed bin/ and lib/ layout.
# Terrapod reads its managed config through the recovery-core library beside
# the command, so any staged copy of the command needs it too.
stage_terrapod_config_reader() {
  bin_dir="$1"
  lib_dir="${bin_dir%/*}/lib/terrapod"

  mkdir -p "$lib_dir"
  cp "$repo_root/dot_local/lib/terrapod/config-toml.sh" "$lib_dir/config-toml.sh"
}

render_terrapod_with_homebrew_prefix() {
  name="$1"
  fixture_prefix="$3"
  rendered_root="$tmp_dir/terrapod-$name"
  rendered_terrapod="$rendered_root/bin/terrapod"
  rendered_prefix_lib="$rendered_root/lib/terrapod/homebrew-prefix.sh"

  mkdir -p "$rendered_root/bin" "$rendered_root/lib/terrapod"
  cp "$terrapod" "$rendered_terrapod"
  cp "$repo_root/dot_local/lib/terrapod/homebrew-paths.sh" "$rendered_root/lib/terrapod/homebrew-paths.sh"
  cp "$repo_root/dot_local/lib/terrapod/github-cli-extension-set.sh" "$rendered_root/lib/terrapod/github-cli-extension-set.sh"
  printf '%s\n' \
    '#!/bin/sh' \
    'TERRAPOD_HOMEBREW_PREFIX_LOADED=1' \
    'terrapod_standard_homebrew_prefix_for_os() {' \
    "  printf '%s\\n' '$fixture_prefix'" \
    '}' \
    >"$rendered_prefix_lib"
  chmod +x "$rendered_terrapod"
  stage_terrapod_config_reader "$rendered_root/bin"
  printf '%s\n' "$rendered_terrapod"
}

assert_no_terrapod_artifacts_under() {
  dir="$1"
  message="$2"
  found_file="$tmp_dir/found-terrapod-artifacts"

  : >"$found_file"
  if [ -d "$dir" ]; then
    find "$dir" \
      \( -name '.terrapod-config.*' \
      -o -name '.terrapod-data.*' \
      -o -name '*.terrapod-backup-*' \
      -o -name '*.terrapod-tmp-*' \
      -o -name '*.terrapod-data-*' \) \
      -print >"$found_file"
  fi

  if [ -s "$found_file" ]; then
    printf '%s\n' "unexpected Terrapod artifacts:" >&2
    sed 's/^/  /' "$found_file" >&2
    fail "$message"
  fi

  pass "$message"
}

mkdir -p "$tmp_dir/bin" "$tmp_dir/home"
system_path="$PATH"
write_gum_stub "$tmp_dir/bin/gum"
no_gum_path="$tmp_dir/no-gum-bin"
write_restricted_path "$no_gum_path" sh

terrapod="$repo_root/dot_local/bin/executable_terrapod"
tpod_source="$repo_root/dot_local/bin/symlink_tpod"
install_warnings_lib="$repo_root/dot_local/lib/terrapod/install-warnings.sh"
executable_selection_helper="$repo_root/dot_local/lib/terrapod/executable_executable-selection"
executable_selection_stub="$tmp_dir/bin/executable-selection"
write_stub "$executable_selection_stub" \
  'if [ -n "${TERRAPOD_EXECUTABLE_SELECTION_PATH_FILE:-}" ]; then' \
  '  printf "%s\n" "${TERRAPOD_MANAGED_PATH:-$PATH}" >"$TERRAPOD_EXECUTABLE_SELECTION_PATH_FILE"' \
  'fi' \
  'if [ -n "${TERRAPOD_EXECUTABLE_SELECTION_ARGS_FILE:-}" ]; then' \
  '  printf "%s %s\n" "${1:-}" "${5:-unset}" >>"$TERRAPOD_EXECUTABLE_SELECTION_ARGS_FILE"' \
  'fi' \
  'if [ -n "${TERRAPOD_EXECUTABLE_SELECTION_SETTINGS_FILE:-}" ]; then' \
  '  printf "%s %s %s\n" "${1:-}" "${3:-}" "${4:-}" >>"$TERRAPOD_EXECUTABLE_SELECTION_SETTINGS_FILE"' \
  'fi' \
  'if [ -n "${TERRAPOD_EXECUTABLE_SELECTION_STDERR:-}" ]; then' \
  '  printf "%s\n" "$TERRAPOD_EXECUTABLE_SELECTION_STDERR" >&2' \
  'fi' \
  'if [ -n "${TERRAPOD_EXECUTABLE_SELECTION_OUTPUT:-}" ]; then' \
  '  if [ "${TERRAPOD_EXECUTABLE_SELECTION_GUIDANCE:-}" = present ]; then' \
  '    printf "%s\n" present >"$TERRAPOD_EXECUTABLE_SELECTION_GUIDANCE_FILE"' \
  '  fi' \
  '  printf "%s\n" "$TERRAPOD_EXECUTABLE_SELECTION_OUTPUT"' \
  '  exit "${TERRAPOD_EXECUTABLE_SELECTION_STATUS:-0}"' \
  'fi' \
  'case "${1:-}" in' \
  '  doctor) printf "%s\n" "Canonical executable selection: ready" ;;' \
  '  status) printf "%s\n" "Executable selection: ready" ;;' \
  'esac'
TERRAPOD_EXECUTABLE_SELECTION_HELPER="$executable_selection_stub"
export TERRAPOD_EXECUTABLE_SELECTION_HELPER
export TERRAPOD_JETENDARD_FONT_HELPER="$repo_root/dot_local/lib/terrapod/executable_jetendard-font"
export TERRAPOD_JETENDARD_SETTINGS_HELPER="$repo_root/dot_local/lib/terrapod/executable_jetendard-settings"

standard_prefix_mapping_path="$tmp_dir/standard-prefix-mapping-path"
mkdir -p "$standard_prefix_mapping_path"

assert_standard_homebrew_prefix_mapping() {
  arch="$1"
  expected_status="$2"
  expected_output="$3"
  message="$4"

  write_stub "$standard_prefix_mapping_path/uname" "printf '%s\\n' '$arch'"
  set +e
  actual_output="$(
    TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=1 TERRAPOD_PROFILE=vps-shell TERRAPOD_MACHINE_ARCH= \
      PATH="$standard_prefix_mapping_path" /bin/sh "$terrapod"
  )"
  actual_status=$?
  set -e

  assert_status "$actual_status" "$expected_status" "$message exits with the expected status"
  if [ "$actual_output" != "$expected_output" ]; then
    fail "$message prints the expected prefix"
  fi
  pass "$message prints the expected prefix"
}

assert_standard_homebrew_prefix_mapping x86_64 0 /home/linuxbrew/.linuxbrew "VPS x86_64 maps to the standard Homebrew prefix"
assert_standard_homebrew_prefix_mapping aarch64 0 /home/linuxbrew/.linuxbrew "VPS aarch64 maps to the standard Homebrew prefix"
assert_standard_homebrew_prefix_mapping arm64 1 "" "VPS arm64 is rejected"
assert_standard_homebrew_prefix_mapping i686 1 "" "VPS 32-bit architecture is rejected"
assert_standard_homebrew_prefix_mapping mystery-arch 1 "" "VPS unknown architecture is rejected"

write_stub "$standard_prefix_mapping_path/uname" 'printf "%s\n" "x86_64"'
write_stub "$standard_prefix_mapping_path/sysctl" \
  'if [ "$*" = "-in sysctl.proc_translated" ]; then printf "%s\n" "1"; exit 0; fi' \
  'exit 1'
set +e
rosetta_prefix_output="$(
  TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=1 TERRAPOD_PROFILE=macos-terminal TERRAPOD_MACHINE_ARCH= \
    PATH="$standard_prefix_mapping_path" /bin/sh "$terrapod"
)"
rosetta_prefix_status=$?
set -e
assert_status "$rosetta_prefix_status" 0 "Rosetta doctor prefix mapping succeeds"
if [ "$rosetta_prefix_output" != /opt/homebrew ]; then
  fail "Rosetta doctor prefix mapping selects Apple Silicon Homebrew"
fi
pass "Rosetta doctor prefix mapping selects Apple Silicon Homebrew"

write_stub "$standard_prefix_mapping_path/sysctl" 'exit 1'
set +e
translated_hook_output="$(
  TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=1 TERRAPOD_PROFILE=macos-terminal \
    TERRAPOD_MACHINE_ARCH=x86_64 TERRAPOD_DARWIN_TRANSLATED=1 \
    PATH="$standard_prefix_mapping_path" /bin/sh "$terrapod"
)"
translated_hook_status=$?
set -e
assert_status "$translated_hook_status" 0 "TERRAPOD_DARWIN_TRANSLATED=1 prefix mapping succeeds"
if [ "$translated_hook_output" != /opt/homebrew ]; then
  fail "TERRAPOD_DARWIN_TRANSLATED=1 selects Apple Silicon Homebrew without sysctl"
fi
pass "TERRAPOD_DARWIN_TRANSLATED=1 selects Apple Silicon Homebrew without sysctl"

write_stub "$standard_prefix_mapping_path/sysctl" \
  'if [ "$*" = "-in sysctl.proc_translated" ]; then printf "%s\n" "1"; exit 0; fi' \
  'exit 1'
set +e
untranslated_hook_output="$(
  TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=1 TERRAPOD_PROFILE=macos-terminal \
    TERRAPOD_MACHINE_ARCH=x86_64 TERRAPOD_DARWIN_TRANSLATED=0 \
    PATH="$standard_prefix_mapping_path" /bin/sh "$terrapod"
)"
untranslated_hook_status=$?
set -e
assert_status "$untranslated_hook_status" 0 "TERRAPOD_DARWIN_TRANSLATED=0 prefix mapping succeeds"
if [ "$untranslated_hook_output" != /usr/local ]; then
  fail "TERRAPOD_DARWIN_TRANSLATED=0 overrides the sysctl translation report"
fi
pass "TERRAPOD_DARWIN_TRANSLATED=0 overrides the sysctl translation report"

write_stub "$standard_prefix_mapping_path/uname" 'printf "%s\n" "mystery-arch"'
set +e
unsupported_override_output="$(
  TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=1 TERRAPOD_PROFILE=vps-shell TERRAPOD_MACHINE_ARCH= \
    TERRAPOD_STANDARD_HOMEBREW_PREFIX="$tmp_dir/must-not-bypass" PATH="$standard_prefix_mapping_path" \
    /bin/sh "$terrapod"
)"
unsupported_override_status=$?
set -e
assert_failure "$unsupported_override_status" "prefix fixture configuration cannot make an unsupported architecture succeed"
if [ -n "$unsupported_override_output" ]; then
  fail "unsupported architecture does not print an overridden Homebrew prefix"
fi
pass "unsupported architecture does not print an overridden Homebrew prefix"

core_records_output="$("$executable_selection_helper" core-records)"
assert_line "$core_records_output" "homebrew-formula|chezmoi|chezmoi" "executable selection exposes live Core Shell Stack records"
assert_line "$core_records_output" "homebrew-formula|git-delta|delta" "executable selection exposes the git-delta command mapping"
assert_line "$core_records_output" "homebrew-formula|neovim|nvim" "executable selection exposes the Neovim command mapping"
assert_line "$core_records_output" "homebrew-formula|ripgrep|rg" "executable selection exposes the ripgrep command mapping"

unset_hook_help_output="$(
  TERRAPOD_PRINT_STANDARD_HOMEBREW_PREFIX=0 \
    TERRAPOD_PROFILE=macos-terminal /bin/sh "$terrapod" help
)"
assert_contains "$unset_hook_help_output" "Terrapod - a small landing pod for your dotfiles" "an unset test hook leaves normal command dispatch alone"

managed_targets="$(
  chezmoi \
    --source "$repo_root" \
    --destination "$tmp_dir/home" \
    managed
)"

assert_line \
  "$managed_targets" \
  ".local/bin/terrapod" \
  "chezmoi manages Terrapod as the primary user-facing command"

assert_line \
  "$managed_targets" \
  ".local/bin/tpod" \
  "chezmoi manages tpod as an alias to Terrapod"

assert_line \
  "$managed_targets" \
  ".local/lib/terrapod/install-warnings.sh" \
  "chezmoi manages the shared install warning marker library"

assert_line \
  "$managed_targets" \
  ".local/lib/terrapod/config-toml.sh" \
  "chezmoi manages the shared managed config reader"

assert_line \
  "$managed_targets" \
  ".local/lib/terrapod/install-warning-script.sh" \
  "chezmoi manages the shared install warning script helper library"

assert_line \
  "$managed_targets" \
  ".local/lib/terrapod/executable-selection" \
  "chezmoi manages the executable selection helper"

terrapod_target="$(
  chezmoi \
    --source "$repo_root" \
    --destination "$tmp_dir/home" \
    target-path dot_local/bin/executable_terrapod
)"
expected_terrapod_target="$tmp_dir/home/.local/bin/terrapod"

if [ "$terrapod_target" != "$expected_terrapod_target" ]; then
  fail "chezmoi installs Terrapod at ~/.local/bin/terrapod; expected '$expected_terrapod_target', got '$terrapod_target'"
fi

pass "chezmoi installs Terrapod at ~/.local/bin/terrapod"

tpod_target="$(
  chezmoi \
    --source "$repo_root" \
    --destination "$tmp_dir/home" \
    target-path dot_local/bin/symlink_tpod
)"
expected_tpod_target="$tmp_dir/home/.local/bin/tpod"

if [ "$tpod_target" != "$expected_tpod_target" ]; then
  fail "chezmoi installs tpod at ~/.local/bin/tpod; expected '$expected_tpod_target', got '$tpod_target'"
fi

pass "chezmoi installs tpod at ~/.local/bin/tpod"

if [ ! -f "$terrapod" ]; then
  fail "Terrapod command source exists"
fi

pass "Terrapod command source exists"

if [ ! -x "$terrapod" ]; then
  fail "Terrapod command source is executable"
fi

pass "Terrapod command source is executable"

if [ ! -f "$tpod_source" ]; then
  fail "tpod alias source exists"
fi

pass "tpod alias source exists"

IFS= read -r tpod_source_line <"$tpod_source"

if [ "$tpod_source_line" != "terrapod" ]; then
  fail "tpod alias points to Terrapod"
fi

pass "tpod alias points to Terrapod"

if [ ! -f "$install_warnings_lib" ]; then
  fail "shared install warning marker library source exists"
fi

pass "shared install warning marker library source exists"

sh -n "$install_warnings_lib" || fail "shared install warning marker library is valid POSIX shell"
pass "shared install warning marker library is valid POSIX shell"

install_warning_script_lib="$repo_root/dot_local/lib/terrapod/install-warning-script.sh"

if [ ! -f "$install_warning_script_lib" ]; then
  fail "shared install warning script helper library exists"
fi
pass "shared install warning script helper library exists"

sh -n "$install_warning_script_lib" || fail "shared install warning script helper library is valid POSIX shell"
pass "shared install warning script helper library is valid POSIX shell"

sh -n "$executable_selection_helper" || fail "executable selection helper is valid POSIX shell"
pass "executable selection helper is valid POSIX shell"

sh -n "$terrapod" || fail "Terrapod command is valid POSIX shell"
pass "Terrapod command is valid POSIX shell"

marker_home="$tmp_dir/marker-home"
marker_xdg_state="$tmp_dir/marker-xdg-state"
marker_dotfiles_probe="$tmp_dir/marker-dotfiles-probe"
mkdir -p "$marker_home" "$marker_dotfiles_probe"

default_marker_dir="$(
  HOME="$marker_home" XDG_STATE_HOME= sh -c '. "$1"; terrapod_install_warning_dir' sh "$install_warnings_lib"
)"
expected_default_marker_dir="$marker_home/.local/state/terrapod/install-warnings"

if [ "$default_marker_dir" != "$expected_default_marker_dir" ]; then
  fail "install warning markers default to HOME-local XDG state; expected '$expected_default_marker_dir', got '$default_marker_dir'"
fi
pass "install warning markers default to HOME-local XDG state"

xdg_marker_dir="$(
  HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_dir' sh "$install_warnings_lib"
)"
expected_xdg_marker_dir="$marker_xdg_state/terrapod/install-warnings"

if [ "$xdg_marker_dir" != "$expected_xdg_marker_dir" ]; then
  fail "install warning markers honor XDG_STATE_HOME; expected '$expected_xdg_marker_dir', got '$xdg_marker_dir'"
fi
pass "install warning markers honor XDG_STATE_HOME"

marker_categories="$(
  sh -c '. "$1"; terrapod_install_warning_categories' sh "$install_warnings_lib"
)"
expected_marker_categories="$(printf '%s\n' homebrew-core homebrew-colima homebrew-desktop-apps ubuntu-bootstrap shell-integrations mise-tools optional-ai-cli-tools jetendard-font jetendard-settings gh-extensions ego-lite grok-build orca-ide grok-bot headless-services)"

if [ "$marker_categories" != "$expected_marker_categories" ]; then
  printf '%s\n' "expected marker categories:" >&2
  printf '%s\n' "$expected_marker_categories" | sed 's/^/  /' >&2
  printf '%s\n' "actual marker categories:" >&2
  printf '%s\n' "$marker_categories" | sed 's/^/  /' >&2
  fail "install warning marker categories are explicit stable slugs"
fi
pass "install warning marker categories are explicit stable slugs"

for warning_category in jetendard-font jetendard-settings; do
  if ! sh -c '. "$1"; terrapod_install_warning_is_category "$2"' sh "$install_warnings_lib" "$warning_category"; then
    fail "install warning marker accepts category: $warning_category"
  fi
done
pass "install warning marker accepts Jetendard categories"

for warning_category in jetendard_font jetendard_setting jetendard-fonts; do
  if sh -c '. "$1"; terrapod_install_warning_is_category "$2"' sh "$install_warnings_lib" "$warning_category"; then
    fail "install warning marker rejects unknown Jetendard spelling: $warning_category"
  fi
done
pass "install warning marker rejects unknown Jetendard category spellings"

HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c \
  '. "$1"; terrapod_install_warning_write homebrew-core "Homebrew core install needs attention" "Run tpod apply after fixing the Homebrew bundle error."' \
  sh "$install_warnings_lib"

homebrew_core_marker="$marker_xdg_state/terrapod/install-warnings/homebrew-core"
if [ ! -f "$homebrew_core_marker" ]; then
  fail "install warning marker write creates the category file under XDG state"
fi
pass "install warning marker write creates the category file under XDG state"

assert_not_contains \
  "$(find "$repo_root" -path '*/install-warnings/*' -print)" \
  "$repo_root" \
  "install warning markers are not written under the Terrapod source repository"

assert_not_contains \
  "$(find "$marker_dotfiles_probe" -path '*/install-warnings/*' -print)" \
  "$marker_dotfiles_probe" \
  "install warning markers are not written under managed dotfiles"

homebrew_core_marker_text="$(cat "$homebrew_core_marker")"
assert_line "$homebrew_core_marker_text" "category='homebrew-core'" "install warning marker schema stores category as shell-friendly key/value data"
assert_line "$homebrew_core_marker_text" "summary='Homebrew core install needs attention'" "install warning marker schema stores summary as shell-friendly key/value data"
assert_line "$homebrew_core_marker_text" "guidance='Run tpod apply after fixing the Homebrew bundle error.'" "install warning marker schema stores guidance as shell-friendly key/value data"

updated_at_line="$(
  printf '%s\n' "$homebrew_core_marker_text" |
    awk -F= '$1 == "updated_at" { print $2 }'
)"
if ! printf '%s\n' "$updated_at_line" | grep -E "^'[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z'$" >/dev/null; then
  fail "install warning marker updated_at is a UTC ISO 8601 timestamp ending in Z"
fi
pass "install warning marker updated_at is a UTC ISO 8601 timestamp ending in Z"

HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c \
  '. "$1"; terrapod_install_warning_write optional-ai-cli-tools "AI CLI tool install needs attention" "Rerun tpod apply after network access is restored."' \
  sh "$install_warnings_lib"

marker_list="$(
  HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_list' sh "$install_warnings_lib"
)"
expected_marker_list="$(printf '%s\n' homebrew-core optional-ai-cli-tools)"
if [ "$marker_list" != "$expected_marker_list" ]; then
  printf '%s\n' "expected marker list:" >&2
  printf '%s\n' "$expected_marker_list" | sed 's/^/  /' >&2
  printf '%s\n' "actual marker list:" >&2
  printf '%s\n' "$marker_list" | sed 's/^/  /' >&2
  fail "install warning marker list returns existing category markers in stable order"
fi
pass "install warning marker list returns existing category markers in stable order"

read_summary="$(
  HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_value homebrew-core summary' sh "$install_warnings_lib"
)"
if [ "$read_summary" != "Homebrew core install needs attention" ]; then
  fail "install warning marker value reader parses expected fields without sourcing marker files"
fi
pass "install warning marker value reader parses expected fields without sourcing marker files"

printf '%s\n' "category='homebrew-core'" "summary='stale'" "guidance='stale'" "updated_at='2000-01-01T00:00:00Z'" "extra='stale'" >"$homebrew_core_marker"
HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c \
  '. "$1"; terrapod_install_warning_write homebrew-core "Homebrew core install recovered with a later warning" "Inspect the latest Homebrew output."' \
  sh "$install_warnings_lib"
homebrew_core_marker_text="$(cat "$homebrew_core_marker")"
assert_contains "$homebrew_core_marker_text" "summary='Homebrew core install recovered with a later warning'" "install warning marker write atomically replaces the category file content"
assert_not_contains "$homebrew_core_marker_text" "extra='stale'" "install warning marker write does not leave stale content from previous marker files"
if find "$marker_xdg_state/terrapod/install-warnings" -name '.homebrew-core.*' -print | grep . >/dev/null; then
  fail "install warning marker write leaves no temporary category files behind"
fi
pass "install warning marker write leaves no temporary category files behind"

HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_clear homebrew-core' sh "$install_warnings_lib"
if [ -e "$homebrew_core_marker" ]; then
  fail "install warning marker clear removes the matching category file"
fi
pass "install warning marker clear removes the matching category file"

if [ ! -f "$marker_xdg_state/terrapod/install-warnings/optional-ai-cli-tools" ]; then
  fail "install warning marker clear does not remove other category files"
fi
pass "install warning marker clear does not remove other category files"

if HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_write unknown-category "bad" "bad"' sh "$install_warnings_lib" 2>/dev/null; then
  fail "install warning marker write rejects unknown categories"
fi
pass "install warning marker write rejects unknown categories"

if HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" sh -c '. "$1"; terrapod_install_warning_write ai-cli-tools "bad" "bad"' sh "$install_warnings_lib" 2>/dev/null; then
  fail "install warning marker write rejects the legacy AI CLI category slug"
fi
pass "install warning marker write rejects the legacy AI CLI category slug"

legacy_marker_home="$tmp_dir/legacy-marker-home"
legacy_marker_state="$tmp_dir/legacy-marker-state"
legacy_marker_dir="$legacy_marker_state/terrapod/install-warnings"
legacy_ai_cli_marker="$legacy_marker_dir/ai-cli-tools"
mkdir -p "$legacy_marker_dir" "$legacy_marker_home"
printf '%s\n' \
  "category='ai-cli-tools'" \
  "summary='Legacy AI CLI tool install needs attention'" \
  "guidance='Rerun tpod apply after network access is restored.'" \
  "updated_at='2026-01-01T00:00:00Z'" \
  >"$legacy_ai_cli_marker"

legacy_marker_list="$(
  HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_list' sh "$install_warnings_lib"
)"
if [ "$legacy_marker_list" != "optional-ai-cli-tools" ]; then
  fail "install warning marker list exposes legacy AI CLI markers through the stable category slug"
fi
pass "install warning marker list exposes legacy AI CLI markers through the stable category slug"

legacy_marker_read="$(
  HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_read optional-ai-cli-tools' sh "$install_warnings_lib"
)"
assert_contains "$legacy_marker_read" "category='optional-ai-cli-tools'" "install warning marker read normalizes legacy AI CLI marker categories"
assert_not_contains "$legacy_marker_read" "category='ai-cli-tools'" "install warning marker read does not expose legacy AI CLI marker categories"

legacy_marker_category="$(
  HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_value optional-ai-cli-tools category' sh "$install_warnings_lib"
)"
if [ "$legacy_marker_category" != "optional-ai-cli-tools" ]; then
  fail "install warning marker category value normalizes legacy AI CLI marker files"
fi
pass "install warning marker category value normalizes legacy AI CLI marker files"

legacy_marker_summary="$(
  HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_value optional-ai-cli-tools summary' sh "$install_warnings_lib"
)"
if [ "$legacy_marker_summary" != "Legacy AI CLI tool install needs attention" ]; then
  fail "install warning marker value falls back to legacy AI CLI marker files"
fi
pass "install warning marker value falls back to legacy AI CLI marker files"

HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write optional-ai-cli-tools "Current AI CLI tool install needs attention" "Rerun tpod apply after network access is restored."' \
  sh "$install_warnings_lib"
if [ ! -f "$legacy_marker_dir/optional-ai-cli-tools" ] || [ -e "$legacy_ai_cli_marker" ]; then
  fail "install warning marker write replaces legacy AI CLI marker files with the stable marker"
fi
pass "install warning marker write replaces legacy AI CLI marker files with the stable marker"
current_marker_summary="$(
  HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_value optional-ai-cli-tools summary' sh "$install_warnings_lib"
)"
if [ "$current_marker_summary" != "Current AI CLI tool install needs attention" ]; then
  fail "install warning marker value prefers stable AI CLI marker files over legacy marker files"
fi
pass "install warning marker value prefers stable AI CLI marker files over legacy marker files"

HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c '. "$1"; terrapod_install_warning_clear optional-ai-cli-tools' sh "$install_warnings_lib"
if [ -e "$legacy_marker_dir/optional-ai-cli-tools" ] || [ -e "$legacy_ai_cli_marker" ]; then
  fail "install warning marker clear removes stable and legacy AI CLI marker files"
fi
pass "install warning marker clear removes stable and legacy AI CLI marker files"

HOME="$legacy_marker_home" XDG_STATE_HOME="$legacy_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write optional-ai-cli-tools "AI CLI tool install needs attention" "Rerun tpod apply after network access is restored."' \
  sh "$install_warnings_lib"
if [ ! -f "$legacy_marker_dir/optional-ai-cli-tools" ] || [ -e "$legacy_ai_cli_marker" ]; then
  fail "install warning marker write stores Optional AI CLI warnings only under the stable category slug"
fi
pass "install warning marker write stores Optional AI CLI warnings only under the stable category slug"

prune_marker_home="$tmp_dir/prune-marker-home"
prune_marker_state="$tmp_dir/prune-marker-state"
prune_marker_dir="$prune_marker_state/terrapod/install-warnings"
mkdir -p "$prune_marker_home" "$prune_marker_dir/subdir"

printf '%s\n' "category='managed-package-migration'" >"$prune_marker_dir/managed-package-migration"
printf '%s\n' "category='homebrew-core'" >"$prune_marker_dir/homebrew-core"
printf '%s\n' "category='optional-ai-cli-tools'" >"$prune_marker_dir/ai-cli-tools"
printf '%s\n' "category='homebrew-core'" >"$prune_marker_dir/.homebrew-core.aB3xY9"

prune_removed="$(
  HOME="$prune_marker_home" XDG_STATE_HOME="$prune_marker_state" sh -c '. "$1"; terrapod_install_warning_prune' sh "$install_warnings_lib"
)"

if [ "$prune_removed" != "managed-package-migration" ]; then
  printf '%s\n' "expected pruned names: managed-package-migration" >&2
  printf '%s\n' "actual pruned names:" >&2
  printf '%s\n' "$prune_removed" | sed 's/^/  /' >&2
  fail "install warning marker prune removes and reports only unrecognized marker files"
fi
pass "install warning marker prune removes and reports only unrecognized marker files"

if [ -e "$prune_marker_dir/managed-package-migration" ]; then
  fail "install warning marker prune deletes retired category marker files"
fi
pass "install warning marker prune deletes retired category marker files"

if [ ! -f "$prune_marker_dir/homebrew-core" ]; then
  fail "install warning marker prune keeps current category marker files"
fi
pass "install warning marker prune keeps current category marker files"

if [ ! -f "$prune_marker_dir/ai-cli-tools" ]; then
  fail "install warning marker prune keeps legacy alias marker files"
fi
pass "install warning marker prune keeps legacy alias marker files"

if [ ! -f "$prune_marker_dir/.homebrew-core.aB3xY9" ]; then
  fail "install warning marker prune keeps in-flight mktemp staging files"
fi
pass "install warning marker prune keeps in-flight mktemp staging files"

if [ ! -d "$prune_marker_dir/subdir" ]; then
  fail "install warning marker prune keeps directories"
fi
pass "install warning marker prune keeps directories"

prune_remaining_list="$(
  HOME="$prune_marker_home" XDG_STATE_HOME="$prune_marker_state" sh -c '. "$1"; terrapod_install_warning_list' sh "$install_warnings_lib"
)"
expected_prune_remaining_list="$(printf '%s\n' homebrew-core optional-ai-cli-tools)"

if [ "$prune_remaining_list" != "$expected_prune_remaining_list" ]; then
  printf '%s\n' "expected remaining categories:" >&2
  printf '%s\n' "$expected_prune_remaining_list" | sed 's/^/  /' >&2
  printf '%s\n' "actual remaining categories:" >&2
  printf '%s\n' "$prune_remaining_list" | sed 's/^/  /' >&2
  fail "install warning marker prune leaves current and legacy categories readable"
fi
pass "install warning marker prune leaves current and legacy categories readable"

staging_prune_home="$tmp_dir/staging-prune-home"
staging_prune_state="$tmp_dir/staging-prune-state"
staging_prune_dir="$staging_prune_state/terrapod/install-warnings"
mkdir -p "$staging_prune_home" "$staging_prune_dir"

printf '%s\n' "category='homebrew-core'" >"$staging_prune_dir/homebrew-core"
printf '%s\n' "category='homebrew-core'" >"$staging_prune_dir/.homebrew-core.fresh1"
printf '%s\n' "category='mise-tools'" >"$staging_prune_dir/.mise-tools.aB3xY9"
touch -t 202001010000 "$staging_prune_dir/.mise-tools.aB3xY9"

staging_prune_removed="$(
  HOME="$staging_prune_home" XDG_STATE_HOME="$staging_prune_state" sh -c '. "$1"; terrapod_install_warning_prune' sh "$install_warnings_lib"
)"

if [ "$staging_prune_removed" != ".mise-tools.aB3xY9" ]; then
  printf '%s\n' "expected pruned names: .mise-tools.aB3xY9" >&2
  printf '%s\n' "actual pruned names:" >&2
  printf '%s\n' "$staging_prune_removed" | sed 's/^/  /' >&2
  fail "install warning marker prune reports reclaimed staging files"
fi
pass "install warning marker prune reports reclaimed staging files"

if [ -e "$staging_prune_dir/.mise-tools.aB3xY9" ]; then
  fail "install warning marker prune reclaims abandoned mktemp staging files"
fi
pass "install warning marker prune reclaims abandoned mktemp staging files"

if [ ! -f "$staging_prune_dir/.homebrew-core.fresh1" ]; then
  fail "install warning marker prune keeps staging files a live write may still own"
fi
pass "install warning marker prune keeps staging files a live write may still own"

if [ ! -f "$staging_prune_dir/homebrew-core" ]; then
  fail "install warning marker prune keeps category marker files while reclaiming staging files"
fi
pass "install warning marker prune keeps category marker files while reclaiming staging files"

prune_missing_state="$tmp_dir/prune-missing-state"
if ! HOME="$prune_marker_home" XDG_STATE_HOME="$prune_missing_state" \
  sh -c '. "$1"; terrapod_install_warning_prune' sh "$install_warnings_lib" >"$tmp_dir/prune-missing.out"; then
  fail "install warning marker prune succeeds when the marker directory is missing"
fi

if [ -s "$tmp_dir/prune-missing.out" ]; then
  fail "install warning marker prune prints nothing when the marker directory is missing"
fi
pass "install warning marker prune succeeds quietly when the marker directory is missing"

prune_locked_state="$tmp_dir/prune-locked-state"
prune_locked_dir="$prune_locked_state/terrapod/install-warnings"
mkdir -p "$prune_locked_dir"
printf '%s\n' "category='managed-package-migration'" >"$prune_locked_dir/managed-package-migration"
chmod 555 "$prune_locked_dir"

if [ -w "$prune_locked_dir" ]; then
  chmod 755 "$prune_locked_dir"
  pass "install warning marker prune removal-failure case is skipped when chmod 555 remains writable"
else
  prune_locked_status=0
  HOME="$prune_marker_home" XDG_STATE_HOME="$prune_locked_state" \
    sh -c '. "$1"; terrapod_install_warning_prune' sh "$install_warnings_lib" \
    >"$tmp_dir/prune-locked.out" 2>/dev/null || prune_locked_status="$?"
  chmod 755 "$prune_locked_dir"

  if [ "$prune_locked_status" -eq 0 ]; then
    fail "install warning marker prune returns non-zero when a removal fails"
  fi

  if [ -s "$tmp_dir/prune-locked.out" ]; then
    fail "install warning marker prune does not report files it failed to remove"
  fi
  pass "install warning marker prune reports removal failures through its exit status"
fi

fake_warning_prefix="$tmp_dir/fake-warning-prefix"
fake_warning_bin="$fake_warning_prefix/bin"
fake_warning_calls="$tmp_dir/fake-warning.calls"
mkdir -p "$fake_warning_bin"
write_stub "$fake_warning_bin/terrapod_install_warning_list" \
  'printf "%s\n" "list" >>"$FAKE_INSTALL_WARNING_CALLS"' \
  'printf "%s\n" homebrew-core'
write_stub "$fake_warning_bin/terrapod_install_warning_value" \
  'printf "%s\n" "value $*" >>"$FAKE_INSTALL_WARNING_CALLS"' \
  'printf "%s\n" spoofed'
write_stub "$fake_warning_bin/terrapod_install_warning_write" \
  'printf "%s\n" "write $*" >>"$FAKE_INSTALL_WARNING_CALLS"'

fake_ai_cli_home="$tmp_dir/fake-ai-cli-home"
mkdir -p "$fake_ai_cli_home/.local/bin"
# These fixtures exercise warning handling, not the vendor installer.
write_stub "$fake_ai_cli_home/.local/bin/claude" 'exit 0'
write_stub "$fake_warning_bin/brew" \
  'case "$1" in' \
  '  shellenv) printf "%s\n" ":" ;;' \
  '  bundle) exit 0 ;;' \
  '  *) exit 64 ;;' \
  'esac'

fake_ai_cli_installer="$tmp_dir/fake-ai-cli-installer.sh"
fake_ai_cli_source="$tmp_dir/fake-ai-cli-source"
mkdir -p "$fake_ai_cli_source"
cp -R "$repo_root/." "$fake_ai_cli_source"
printf '%s\n' \
  '#!/bin/sh' \
  'TERRAPOD_HOMEBREW_PREFIX_LOADED=1' \
  'terrapod_standard_homebrew_prefix_for_os() {' \
  "  printf '%s\\n' '$fake_warning_prefix'" \
  '}' \
  >"$fake_ai_cli_source/dot_local/lib/terrapod/homebrew-prefix.sh"
chezmoi execute-template \
  --source "$fake_ai_cli_source" \
  --override-data "{\"chezmoi\":{\"os\":\"darwin\",\"sourceDir\":\"$repo_root\"},\"enableAiCliTools\":true}" \
  --file "$fake_ai_cli_source/.chezmoiscripts/run_before_60-install-ai-cli-tools.sh.tmpl" \
  >"$fake_ai_cli_installer"

if ! HOME="$fake_ai_cli_home" FAKE_INSTALL_WARNING_CALLS="$fake_warning_calls" TERRAPOD_MACHINE_ARCH=aarch64 PATH="$fake_warning_bin:/usr/bin:/bin" /bin/sh "$fake_ai_cli_installer" >"$tmp_dir/fake-ai-cli-installer.out" 2>"$tmp_dir/fake-ai-cli-installer.err"; then
  fail "rendered installer fixture succeeds when the Homebrew AI CLI bundle succeeds"
fi

if [ -e "$fake_warning_calls" ]; then
  fail "installer scripts ignore PATH fake install warning helpers"
fi
pass "installer scripts ignore PATH fake install warning helpers"

fake_ai_cli_write_failure_home="$tmp_dir/fake-ai-cli-write-failure-home"
fake_ai_cli_warning_stub="$tmp_dir/fake-ai-cli-warning-stub.sh"
mkdir -p "$fake_ai_cli_write_failure_home/.local/bin"
write_stub "$fake_ai_cli_write_failure_home/.local/bin/claude" 'exit 0'
cat >"$fake_ai_cli_warning_stub" <<'STUB'
terrapod_install_warning_write() {
  printf "%s\n" "write failed:$*" >&2
  return 1
}
terrapod_install_warning_clear() {
  return 0
}
STUB
write_stub "$fake_ai_cli_write_failure_home/.local/bin/brew" \
  'case "$1" in' \
  '  shellenv) printf "%s\n" ":" ;;' \
  '  bundle) exit 42 ;;' \
  '  *) exit 64 ;;' \
  'esac'

# The script inlines install-warnings.sh, so the stub is appended after the
# category assignment to override the real definitions.
fake_ai_cli_write_failure_installer="$tmp_dir/fake-ai-cli-write-failure-installer.sh"
fake_ai_cli_write_failure_source="$tmp_dir/fake-ai-cli-write-failure-source"
mkdir -p "$fake_ai_cli_write_failure_source"
cp -R "$repo_root/." "$fake_ai_cli_write_failure_source"
printf '%s\n' \
  '#!/bin/sh' \
  'TERRAPOD_HOMEBREW_PREFIX_LOADED=1' \
  'terrapod_standard_homebrew_prefix_for_os() {' \
  "  printf '%s\\n' '$fake_ai_cli_write_failure_home/.local'" \
  '}' \
  >"$fake_ai_cli_write_failure_source/dot_local/lib/terrapod/homebrew-prefix.sh"
chezmoi execute-template \
  --source "$fake_ai_cli_write_failure_source" \
  --override-data '{"chezmoi":{"os":"darwin"},"enableAiCliTools":true}' \
  --file "$fake_ai_cli_write_failure_source/.chezmoiscripts/run_before_60-install-ai-cli-tools.sh.tmpl" \
  | sed \
    -e "/^AI_CLI_WARNING_CATEGORY=/r $fake_ai_cli_warning_stub" \
  >"$fake_ai_cli_write_failure_installer"

fake_ai_cli_write_failure_status=0
HOME="$fake_ai_cli_write_failure_home" TERRAPOD_MACHINE_ARCH=aarch64 PATH="$fake_ai_cli_write_failure_home/.local/bin:/usr/bin:/bin" /bin/sh "$fake_ai_cli_write_failure_installer" >"$tmp_dir/fake-ai-cli-write-failure.out" 2>"$tmp_dir/fake-ai-cli-write-failure.err" || fake_ai_cli_write_failure_status=$?
if [ "$fake_ai_cli_write_failure_status" -eq 0 ]; then
  fail "rendered installer fixture fails when optional AI CLI failures cannot be recorded after marker write failure"
fi
pass "rendered installer fixture fails when optional AI CLI failures cannot be recorded after marker write failure"

help_output="$(TERRAPOD_PROFILE=macos-terminal sh "$terrapod" help)"
help_with_marker_output="$(
  HOME="$marker_home" XDG_STATE_HOME="$marker_xdg_state" TERRAPOD_PROFILE=macos-terminal sh "$terrapod" help
)"
assert_not_contains "$help_with_marker_output" "Install warnings" "Terrapod help does not read or summarize install warning markers"
assert_not_contains "$help_with_marker_output" "Warning:" "Terrapod help remains warning-free when install warning markers exist"

ln -s "$terrapod" "$tmp_dir/bin/tpod"
stage_terrapod_config_reader "$tmp_dir/bin"
tpod_help_output="$(TERRAPOD_PROFILE=macos-terminal PATH="$tmp_dir/bin:/usr/bin:/bin" "$tmp_dir/bin/tpod" help)"

if [ "$tpod_help_output" != "$help_output" ]; then
  fail "tpod shows the same help as Terrapod"
fi

pass "tpod shows the same help as Terrapod"

assert_contains \
  "$help_output" \
  "Terrapod - a small landing pod for your dotfiles" \
  "Terrapod help introduces the landing pod product promise"

assert_contains \
  "$help_output" \
  "Uses chezmoi underneath; keeps package-manager upgrades outside its scope." \
  "Terrapod help states chezmoi and package-manager boundaries"

assert_contains \
  "$help_output" \
  "Usage:" \
  "Terrapod help shows usage"

assert_contains \
  "$help_output" \
  "Commands:" \
  "Terrapod help shows command list"

assert_contains \
  "$help_output" \
  "tpod [help|--help|-h]" \
  "Terrapod help documents short help command"

assert_contains \
  "$help_output" \
  "tpod setup" \
  "Terrapod help documents short setup command"

assert_contains \
  "$help_output" \
  "tpod configure [--yes] <minimal|development|workstation>" \
  "Terrapod help documents short Preset configuration"

assert_contains \
  "$help_output" \
  "tpod status" \
  "Terrapod help documents short status command"

assert_contains \
  "$help_output" \
  "tpod doctor" \
  "Terrapod help documents short doctor command"

assert_contains \
  "$help_output" \
  "tpod doctor [--payloads]" \
  "Terrapod help documents the doctor payload listing"

assert_contains \
  "$help_output" \
  "tpod diff" \
  "Terrapod help documents short diff command"

assert_contains \
  "$help_output" \
  "tpod apply" \
  "Terrapod help documents short apply command"

assert_contains \
  "$help_output" \
  "tpod update" \
  "Terrapod help documents short update command"

assert_contains \
  "$help_output" \
  "tpod chezmoi -- <args...>" \
  "Terrapod help documents the raw chezmoi escape hatch"

assert_contains \
  "$help_output" \
  "tpod configure --yes development" \
  "Terrapod help shows a non-interactive configure example"

assert_contains \
  "$help_output" \
  "Set TERRAPOD_ASSUME_YES=1 for the same effect." \
  "Terrapod help documents the configure confirmation environment variable"

assert_contains \
  "$help_output" \
  "Required when configure runs without a terminal." \
  "Terrapod help states that configure needs the flag without a terminal"

assert_contains \
  "$help_output" \
  "terrapod also works as the full command." \
  "Terrapod help documents the full command note"

assert_not_contains \
  "$help_output" \
  "terrapod setup" \
  "Terrapod help does not use old setup copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod configure <minimal|development|workstation>" \
  "Terrapod help does not use old configure copyable command"

assert_contains \
  "$help_output" \
  "tpod apply" \
  "Terrapod help examples lead with the short apply command"

assert_not_contains \
  "$help_output" \
  "terrapod status" \
  "Terrapod help does not use old status copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod doctor" \
  "Terrapod help does not use old doctor copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod diff" \
  "Terrapod help does not use old diff copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod apply" \
  "Terrapod help does not use old apply copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod update" \
  "Terrapod help does not use old update copyable command"

assert_not_contains \
  "$help_output" \
  "terrapod chezmoi -- <args...>" \
  "Terrapod help does not use old raw chezmoi copyable command"

assert_contains \
  "$help_output" \
  "setup" \
  "Terrapod help describes setup"

assert_contains \
  "$help_output" \
  "status" \
  "Terrapod help documents status"

assert_contains \
  "$help_output" \
  "doctor" \
  "Terrapod help documents doctor"

assert_no_ansi_escape "$help_output" "captured Terrapod help is plain without ANSI escapes"
assert_no_routine_emoji "$help_output" "captured Terrapod help has no routine emoji"

tty_help_output="$(run_command_in_pty xterm unset sh "$terrapod" help)"
assert_has_ansi_escape "$tty_help_output" "TTY Terrapod help uses ANSI visual treatment when supported"

tty_status_output="$(run_command_in_pty xterm unset sh "$terrapod" status)"
assert_has_ansi_escape "$tty_status_output" "TTY Terrapod status uses ANSI visual treatment when supported"
assert_not_contains_ansi_before "$tty_status_output" "macOS Terminal Profile" "TTY Terrapod status keeps profile value neutral"
assert_not_contains_ansi_after "$tty_status_output" "macOS Terminal Profile" "TTY Terrapod status does not color through profile value"
assert_not_contains_colored_phrase "$tty_status_output" "Profile: macOS Terminal Profile" "TTY Terrapod status does not color profile label and value as one phrase"

no_color_tty_help_output="$(run_command_in_pty xterm set sh "$terrapod" help)"
assert_no_ansi_escape "$no_color_tty_help_output" "TTY Terrapod help is plain when NO_COLOR is set"

empty_no_color_tty_help_output="$(run_command_in_pty xterm empty sh "$terrapod" help)"
assert_no_ansi_escape "$empty_no_color_tty_help_output" "TTY Terrapod help is plain when NO_COLOR is set to an empty value"

dumb_help_output="$(TERM=dumb TERRAPOD_PROFILE=macos-terminal sh "$terrapod" help)"
assert_no_ansi_escape "$dumb_help_output" "TERM=dumb Terrapod help is plain without ANSI escapes"

macos_help_output="$(TERRAPOD_PROFILE=macos-terminal sh "$terrapod" help)"

assert_contains \
  "$macos_help_output" \
  "tpod configure [--yes] <minimal|development|workstation>" \
  "macOS Terminal Profile help exposes workstation Preset"

vps_help_output="$(TERRAPOD_PROFILE=vps-shell sh "$terrapod" help)"

assert_contains \
  "$vps_help_output" \
  "tpod configure [--yes] <minimal|development>" \
  "VPS Shell Profile help hides workstation Preset"

assert_not_contains \
  "$vps_help_output" \
  "workstation" \
  "VPS Shell Profile help does not mention workstation anywhere"

if PATH="/usr/bin:/bin" TERRAPOD_PROFILE=vps-shell TERRAPOD_CHEZMOI_CONFIG= HOME="$tmp_dir/home" XDG_CONFIG_HOME="$tmp_dir/xdg" sh "$terrapod" configure workstation >"$tmp_dir/vps-workstation.out" 2>"$tmp_dir/vps-workstation.err"; then
  fail "VPS Shell Profile rejects workstation Preset"
fi
pass "VPS Shell Profile rejects workstation Preset"

if [ -e "$tmp_dir/xdg/chezmoi/chezmoi.toml" ]; then
  fail "VPS Shell Profile rejects workstation Preset before writing config"
fi
pass "VPS Shell Profile rejects workstation Preset before writing config"

assert_no_terrapod_artifacts_under \
  "$tmp_dir/xdg/chezmoi" \
  "VPS Shell Profile workstation rejection leaves no Terrapod artifacts"

vps_workstation_error="$(cat "$tmp_dir/vps-workstation.err")"

assert_contains \
  "$vps_workstation_error" \
  "workstation Preset is only available for the macOS Terminal Profile" \
  "VPS Shell Profile explains workstation Preset rejection"

assert_not_contains \
  "$vps_workstation_error" \
  "gum is required" \
  "VPS Shell Profile no-gum workstation rejection does not require gum"

setup_home="$tmp_dir/setup-home"
setup_xdg="$tmp_dir/setup-xdg"
setup_output="$tmp_dir/setup.out"
setup_responses="$tmp_dir/setup.responses"
setup_gum_log="$tmp_dir/setup-gum.log"
setup_config="$setup_xdg/chezmoi/chezmoi.toml"
mkdir -p "$setup_home"
write_gum_responses "$setup_responses" preset=development write=yes \
  enableDevelopmentWorkspace=yes \
  enableMacosAppGroupTerminalApps=yes enableMacosAppGroupAutomation=yes \
  enableMacosAppGroupLauncher=yes enableMacosAppGroupMonitoring=yes \
  enableMacosAppGroupDevelopmentApps=yes enableMacosAppGroupMobileDev=yes \
  enableMacosAppGroupBrowsers=yes enableMacosAppGroupAiApps=yes enableColimaDockerHost=no

if ! run_terrapod_setup_command macos-terminal "$setup_responses" "$setup_home" "$setup_xdg" "$setup_output" "$setup_gum_log"; then
  sed 's/^/  /' "$setup_output" >&2
  fail "macOS Terminal Profile setup uses gum prompts before final confirmation and completes with development"
fi
pass "macOS Terminal Profile setup uses gum prompts before final confirmation and completes with development"

setup_output_text="$(cat "$setup_output")"
setup_gum_log_text="$(cat "$setup_gum_log")"
assert_setup_questions "$setup_gum_log" macos-terminal true
assert_contains "$setup_output_text" "🌱 Terrapod Setup" "gum setup prints a rich setup heading"
assert_contains "$setup_output_text" "Profile  macOS Terminal Profile" "gum setup shows detected macOS profile in aligned setup context"
assert_contains "$setup_output_text" "Choose a Preset" "gum setup labels the Preset choice section"
assert_not_contains "$setup_output_text" "Preset guide:" "gum setup does not print a separate Preset guide"
assert_contains "$setup_output_text" "Settings to write:" "gum setup shows concrete settings summary"
assert_contains "$setup_output_text" "Customize Terrapod settings." "gum setup offers sequential setting customization"
assert_not_contains "$setup_output_text" "Option guide:" "gum setup does not print a separate option guide"
assert_contains "$setup_output_text" "Optional Development Workspace" "gum setup shows Optional Development Workspace setting title"
assert_contains "$setup_output_text" "  Dev Zellij layouts." "gum setup describes Optional Development Workspace under its title"
assert_contains "$setup_output_text" "  Includes:" "gum setup groups workspace inclusions"
assert_contains "$setup_output_text" "    - Optional Editor Stack" "gum setup lists Optional Editor Stack as included by workspace"
assert_contains "$setup_output_text" "    - Optional AI Tool Stack" "gum setup lists Optional AI Tool Stack as included by workspace"
assert_not_contains "$setup_output_text" "Optional Development Workspace: Dev Zellij layouts; also includes Editor and AI tool stacks." "gum setup no longer prints workspace description before the setting title"
assert_not_contains "$setup_output_text" "Optional Editor Stack: included by Optional Development Workspace" "gum setup no longer repeats workspace-included Editor Stack as a standalone message"
assert_not_contains "$setup_output_text" "Optional AI Tool Stack: included by Optional Development Workspace" "gum setup no longer repeats workspace-included AI Tool Stack as a standalone message"
assert_contains "$setup_output_text" "terminal-apps" "gum setup leads terminal-apps App Group prompt with the group name"
assert_contains "$setup_output_text" "  Installs Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR." "gum setup describes terminal-apps under its group name, fonts included"
assert_contains "$setup_output_text" "automation" "gum setup leads automation App Group prompt with the group name"
assert_contains "$setup_output_text" "  Installs Hammerspoon, Karabiner-Elements, and Scroll Reverser." "gum setup describes automation under its group name"
assert_contains "$setup_output_text" "development-apps" "gum setup leads development-apps App Group prompt with the group name"
assert_contains "$setup_output_text" "  Installs Zed, Orca ADE, OrbStack, and the Grok Build desktop app." "gum setup lists Zed, Orca ADE, OrbStack, and the Grok Build desktop app in the development-apps App Group"
assert_contains "$setup_output_text" "  Trusts only the fully-qualified stablyai/orca/orca cask, not the entire stablyai/orca tap." "gum setup discloses Orca's cask-specific trust boundary"
assert_contains "$setup_output_text" "  Installs Android Studio and Maestro." "gum setup lists Android Studio and Maestro in the mobile-dev App Group"
assert_contains "$setup_output_text" "  Sets ANDROID_HOME and JAVA_HOME for Android builds." "gum setup discloses that the mobile-dev App Group changes the shell environment"
assert_contains "$setup_output_text" "enableEditorStack = true" "gum setup summary includes concrete Editor Stack setting"
assert_contains "$setup_output_text" "enableMacosAppGroupMonitoring = true" "gum setup summary includes concrete macOS App Group setting"
assert_contains "$setup_output_text" "enableMacosAppGroupDevelopmentApps = true" "gum setup summary includes concrete development-apps App Group setting"
assert_contains "$setup_output_text" "Configured Terrapod Preset 'development'" "gum setup reports successful configuration"
assert_contains "$setup_gum_log_text" "gum args: style" "gum setup uses gum style for setup-only presentation"
assert_contains "$setup_gum_log_text" "gum args: choose" "gum setup uses gum choose for Preset selection"
assert_contains "$setup_gum_log_text" "gum stdin: minimal      Core shell/runtime baseline:minimal" "gum setup offers minimal Preset with nearby explanation"
assert_contains "$setup_gum_log_text" "gum stdin: development  Coding machine with editor, AI CLI, workspace:development" "gum setup offers development Preset with nearby explanation"
assert_contains "$setup_gum_log_text" "gum stdin: workstation  macOS workstation with development setup and app groups:workstation" "gum setup offers workstation Preset with nearby explanation"
assert_contains "$setup_gum_log_text" "gum args: confirm Enable Optional Development Workspace?" "gum setup asks stable Enable question for Optional Development Workspace"
assert_contains "$setup_gum_log_text" " --affirmative Keep enabled" "gum setup uses Keep enabled action for enabled Preset-proposed values"
assert_contains "$setup_gum_log_text" " --negative Disable" "gum setup uses Disable action for enabled Preset-proposed values"
assert_contains "$setup_gum_log_text" "gum args: confirm Enable terminal-apps?" "gum setup asks stable Enable question for terminal-apps"
assert_contains "$setup_gum_log_text" " --affirmative Enable" "gum setup uses Enable action for disabled Preset-proposed values"
assert_contains "$setup_gum_log_text" " --negative Keep disabled" "gum setup uses Keep disabled action for disabled Preset-proposed values"
assert_contains "$setup_gum_log_text" "gum args: confirm Enable development-apps?" "gum setup asks stable Enable question for development-apps"
assert_contains "$setup_gum_log_text" "gum args: confirm Write these Terrapod settings" "gum setup asks final confirmation with gum confirm"
assert_first_occurrence_before "$setup_output_text" "Profile  macOS Terminal Profile" "Customize Terrapod settings." "gum setup shows profile before settings customization"
assert_first_occurrence_before "$setup_output_text" "Choose a Preset" "Customize Terrapod settings." "gum setup presents Preset selection before customization"
assert_first_occurrence_before "$setup_output_text" "Optional Development Workspace" "    - Optional Editor Stack" "gum setup groups included stacks under Optional Development Workspace"
assert_first_occurrence_before "$setup_output_text" "Customize Terrapod settings." "Settings to write:" "gum setup shows customized settings before summary"

if [ ! -f "$setup_config" ]; then
  fail "gum setup writes config after final confirmation"
fi
pass "gum setup writes config after final confirmation"

dumb_setup_home="$tmp_dir/dumb-setup-home"
dumb_setup_xdg="$tmp_dir/dumb-setup-xdg"
dumb_setup_output="$tmp_dir/dumb-setup.out"
mkdir -p "$dumb_setup_home"

if TERRAPOD_GUM_RESPONSES="$tmp_dir/dumb.responses" TERRAPOD_GUM_LOG="$tmp_dir/dumb-gum.log" \
  PATH="$tmp_dir/bin:/usr/bin:/bin" \
  run_setup_in_pty macos-terminal dumb "$dumb_setup_home" "$dumb_setup_xdg" >"$dumb_setup_output" 2>&1; then
  sed 's/^/  /' "$dumb_setup_output" >&2
  fail "TERM=dumb setup fails instead of falling back to plain prompts"
fi
pass "TERM=dumb setup fails instead of falling back to plain prompts"

dumb_setup_output_text="$(cat "$dumb_setup_output")"
assert_contains "$dumb_setup_output_text" "requires an interactive terminal supported by gum" "TERM=dumb setup explains unsupported terminal environment"

vps_setup_home="$tmp_dir/vps-setup-home"
vps_setup_xdg="$tmp_dir/vps-setup-xdg"
vps_setup_output="$tmp_dir/vps-setup.out"
vps_setup_responses="$tmp_dir/vps-setup.responses"
vps_setup_gum_log="$tmp_dir/vps-setup-gum.log"
mkdir -p "$vps_setup_home"
write_gum_responses "$vps_setup_responses" preset=workstation

if run_terrapod_setup_command vps-shell "$vps_setup_responses" "$vps_setup_home" "$vps_setup_xdg" "$vps_setup_output" "$vps_setup_gum_log"; then
  fail "VPS Shell Profile setup rejects workstation Preset"
fi
pass "VPS Shell Profile setup rejects workstation Preset"

vps_setup_output_text="$(cat "$vps_setup_output")"
assert_contains "$vps_setup_output_text" "Profile  VPS Shell Profile" "VPS setup shows detected profile before rejection"
assert_contains "$vps_setup_output_text" "workstation Preset is only available for the macOS Terminal Profile" "VPS setup explains workstation rejection"
vps_setup_gum_log_text="$(cat "$vps_setup_gum_log")"
assert_contains "$vps_setup_gum_log_text" "gum args: choose" "VPS setup uses gum choose for Preset selection"
assert_contains "$vps_setup_gum_log_text" "gum stdin: minimal      Core shell/runtime baseline:minimal" "VPS setup offers minimal Preset with nearby explanation"
assert_contains "$vps_setup_gum_log_text" "gum stdin: development  Coding machine with editor, AI CLI, workspace:development" "VPS setup offers development Preset with nearby explanation"
assert_not_contains "$vps_setup_gum_log_text" "workstation" "VPS setup does not offer workstation Preset"

if [ -e "$vps_setup_xdg/chezmoi/chezmoi.toml" ]; then
  fail "VPS rejected setup does not write config"
fi
pass "VPS rejected setup does not write config"

assert_no_terrapod_artifacts_under "$vps_setup_xdg" "VPS rejected setup leaves no Terrapod artifacts"

preset_cancel_home="$tmp_dir/preset-cancel-home"
preset_cancel_xdg="$tmp_dir/preset-cancel-xdg"
preset_cancel_output="$tmp_dir/preset-cancel.out"
preset_cancel_responses="$tmp_dir/preset-cancel.responses"
preset_cancel_gum_log="$tmp_dir/preset-cancel-gum.log"
preset_cancel_config="$preset_cancel_xdg/chezmoi/chezmoi.toml"
mkdir -p "$preset_cancel_home"
write_gum_responses "$preset_cancel_responses" preset=__CANCEL__

if run_terrapod_setup_command macos-terminal "$preset_cancel_responses" "$preset_cancel_home" "$preset_cancel_xdg" "$preset_cancel_output" "$preset_cancel_gum_log"; then
  fail "Preset selection cancellation exits non-zero"
fi
pass "Preset selection cancellation exits non-zero"

preset_cancel_output_text="$(cat "$preset_cancel_output")"
assert_contains "$preset_cancel_output_text" "setup cancelled" "Preset selection cancellation preserves setup cancellation guidance"
assert_not_contains "$preset_cancel_output_text" "no Terrapod Preset selected" "Preset selection cancellation is not reported as missing selection"

if [ -e "$preset_cancel_config" ]; then
  fail "Preset selection cancellation does not write config"
fi
pass "Preset selection cancellation does not write config"

assert_no_terrapod_artifacts_under "$preset_cancel_xdg" "Preset selection cancellation leaves no Terrapod artifacts"

gum_error_home="$tmp_dir/gum-error-home"
gum_error_xdg="$tmp_dir/gum-error-xdg"
gum_error_output="$tmp_dir/gum-error.out"
gum_error_responses="$tmp_dir/gum-error.responses"
gum_error_gum_log="$tmp_dir/gum-error-gum.log"
gum_error_config="$gum_error_xdg/chezmoi/chezmoi.toml"
mkdir -p "$gum_error_home"
write_gum_responses "$gum_error_responses" preset=minimal enableDevelopmentWorkspace=__ERROR__

if run_terrapod_setup_command macos-terminal "$gum_error_responses" "$gum_error_home" "$gum_error_xdg" "$gum_error_output" "$gum_error_gum_log"; then
  fail "setup fails when gum returns an operational error"
fi
pass "setup fails when gum returns an operational error"

gum_error_output_text="$(cat "$gum_error_output")"
assert_contains "$gum_error_output_text" "gum failed during Terrapod Setup" "gum operational error explains gum failure"
assert_contains "$gum_error_output_text" "rerun 'tpod setup'" "gum operational error gives rerun guidance with tpod"
assert_not_contains "$gum_error_output_text" "rerun 'terrapod setup'" "gum operational error avoids old rerun command"
assert_not_contains "$gum_error_output_text" "setup cancelled" "gum operational error is not reported as cancellation"

if [ -e "$gum_error_config" ]; then
  fail "gum operational error does not write config"
fi
pass "gum operational error does not write config"

assert_no_terrapod_artifacts_under "$gum_error_xdg" "gum operational error leaves no Terrapod artifacts"

missing_gum_home="$tmp_dir/missing-gum-home"
missing_gum_xdg="$tmp_dir/missing-gum-xdg"
missing_gum_output="$tmp_dir/missing-gum.out"
mkdir -p "$missing_gum_home"

if printf '%s\n' "workstation" |
  PATH="$no_gum_path" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG= HOME="$missing_gum_home" XDG_CONFIG_HOME="$missing_gum_xdg" sh "$terrapod" setup >"$missing_gum_output" 2>&1; then
  fail "setup fails when gum is missing"
fi
pass "setup fails when gum is missing"

missing_gum_output_text="$(cat "$missing_gum_output")"
assert_contains "$missing_gum_output_text" "gum is required before Terrapod Setup can run" "missing gum setup explains gum requirement"
assert_contains "$missing_gum_output_text" "Install gum, then rerun Terrapod Setup" "missing gum setup gives rerun guidance"
assert_not_contains "$missing_gum_output_text" "Configured Terrapod Preset" "missing gum setup does not fall back to configure success"

if [ -e "$missing_gum_xdg/chezmoi/chezmoi.toml" ]; then
  fail "missing gum setup does not write config"
fi
pass "missing gum setup does not write config"

assert_no_terrapod_artifacts_under "$missing_gum_xdg" "missing gum setup leaves no Terrapod artifacts"

old_gum_home="$tmp_dir/old-gum-home"
old_gum_xdg="$tmp_dir/old-gum-xdg"
old_gum_output="$tmp_dir/old-gum.out"
old_gum_log="$tmp_dir/old-gum.log"
old_gum_path="$tmp_dir/old-gum-bin"
mkdir -p "$old_gum_home" "$old_gum_path"
write_old_gum_stub "$old_gum_path/gum"

if TERRAPOD_GUM_RESPONSES="$tmp_dir/old-gum.responses" TERRAPOD_GUM_LOG="$old_gum_log" \
  PATH="$old_gum_path:/usr/bin:/bin" \
  run_setup_in_pty macos-terminal xterm "$old_gum_home" "$old_gum_xdg" >"$old_gum_output" 2>&1; then
  sed 's/^/  /' "$old_gum_output" >&2
  fail "setup rejects gum without choose label support"
fi
pass "setup rejects gum without choose label support"

old_gum_output_text="$(cat "$old_gum_output")"
old_gum_log_text="$(cat "$old_gum_log")"
assert_contains "$old_gum_output_text" "gum is too old for Terrapod Setup" "old gum setup explains the unsupported gum capability"
assert_contains "$old_gum_output_text" "Upgrade gum, then rerun Terrapod Setup" "old gum setup gives upgrade guidance"
assert_contains "$old_gum_output_text" "Homebrew: HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade gum || HOMEBREW_NO_AUTO_UPDATE=1 brew install gum" "old gum setup gives explicit Homebrew upgrade guidance"
assert_contains "$old_gum_output_text" "APT: sudo apt-get update && sudo apt-get install --only-upgrade gum" "old gum setup gives explicit APT upgrade guidance"
assert_contains "$old_gum_output_text" "replace the older gum earlier on PATH" "old gum setup explains manually installed gum shadowing"
assert_not_contains "$old_gum_output_text" "rerun the installer" "old gum setup does not suggest rerunning the installer"
assert_contains "$old_gum_log_text" "gum args: choose --help" "old gum setup checks choose label support"
assert_not_contains "$old_gum_log_text" "gum args: choose --label-delimiter" "old gum setup fails before using label-delimiter"

if [ -e "$old_gum_xdg/chezmoi/chezmoi.toml" ]; then
  fail "old gum setup does not write config"
fi
pass "old gum setup does not write config"

assert_no_terrapod_artifacts_under "$old_gum_xdg" "old gum setup leaves no Terrapod artifacts"

noninteractive_setup_home="$tmp_dir/noninteractive-setup-home"
noninteractive_setup_xdg="$tmp_dir/noninteractive-setup-xdg"
noninteractive_setup_output="$tmp_dir/noninteractive-setup.out"
mkdir -p "$noninteractive_setup_home"

if TERRAPOD_GUM_RESPONSES="$tmp_dir/noninteractive.responses" TERRAPOD_GUM_LOG="$tmp_dir/noninteractive-gum.log" \
  PATH="$tmp_dir/bin:/usr/bin:/bin" TERM=xterm TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG= HOME="$noninteractive_setup_home" XDG_CONFIG_HOME="$noninteractive_setup_xdg" sh "$terrapod" setup >"$noninteractive_setup_output" 2>&1 </dev/null; then
  fail "setup fails when stdin is not interactive"
fi
pass "setup fails when stdin is not interactive"

noninteractive_setup_output_text="$(cat "$noninteractive_setup_output")"
assert_contains "$noninteractive_setup_output_text" "requires an interactive terminal supported by gum" "non-interactive setup explains terminal requirement"

assert_contains \
  "$help_output" \
  "Expand a Preset into concrete chezmoi data values." \
  "Terrapod help describes Preset configuration"

assert_contains \
  "$help_output" \
  "Run raw chezmoi for advanced maintenance." \
  "Terrapod help describes raw chezmoi as advanced maintenance"

default_output="$(sh "$terrapod")"

assert_contains \
  "$default_output" \
  "Terrapod - a small landing pod for your dotfiles" \
  "Terrapod with no arguments shows help"

dash_help_output="$(sh "$terrapod" --help)"

assert_contains \
  "$dash_help_output" \
  "Terrapod - a small landing pod for your dotfiles" \
  "Terrapod --help shows help"

if sh "$terrapod" frobnicate >"$tmp_dir/unknown.out" 2>"$tmp_dir/unknown.err"; then
  fail "unknown Terrapod subcommands fail"
fi

unknown_error="$(cat "$tmp_dir/unknown.err")"

assert_contains \
  "$unknown_error" \
  "terrapod: unknown command: frobnicate" \
  "unknown Terrapod subcommands name the rejected command"

assert_contains \
  "$unknown_error" \
  "Run 'tpod help' for usage." \
  "unknown Terrapod subcommands point to help"

export CHEZMOI_CALL_FILE="$tmp_dir/chezmoi.args"

write_stub "$tmp_dir/bin/chezmoi" \
  ': >"$CHEZMOI_CALL_FILE"' \
  'for arg do' \
  '  printf "%s\n" "$arg" >>"$CHEZMOI_CALL_FILE"' \
  'done' \
  'exit 0'

export PATH="$tmp_dir/bin:/usr/bin:/bin"

sh "$terrapod" chezmoi -- status --include files

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "Terrapod passes raw arguments to chezmoi after --" \
  status --include files

"$tmp_dir/bin/tpod" chezmoi -- diff

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "tpod uses the same raw chezmoi escape hatch as Terrapod" \
  diff

if sh "$terrapod" chezmoi status >"$tmp_dir/missing-separator.out" 2>"$tmp_dir/missing-separator.err"; then
  fail "raw chezmoi escape hatch requires -- separator"
fi

missing_separator_error="$(cat "$tmp_dir/missing-separator.err")"

assert_contains \
  "$missing_separator_error" \
  "terrapod: raw chezmoi commands must be separated with '--'" \
  "Terrapod explains missing raw chezmoi separator"

if sh "$terrapod" chezmoi -- >"$tmp_dir/missing-command.out" 2>"$tmp_dir/missing-command.err"; then
  fail "raw chezmoi escape hatch requires a command after --"
fi

missing_command_error="$(cat "$tmp_dir/missing-command.err")"

assert_contains \
  "$missing_command_error" \
  "terrapod: raw chezmoi command is required" \
  "Terrapod explains missing raw chezmoi command"

status_config="$tmp_dir/status-macos.toml"
render_complete_config macos-terminal \
  enableEditorStack=true enableAiCliTools=true \
  enableDevelopmentWorkspace=true enableMacosAppGroupTerminalApps=true \
  enableMacosAppGroupAutomation=true enableMacosAppGroupLauncher=true \
  enableMacosAppGroupDevelopmentApps=true enableMacosAppGroupMobileDev=true \
  enableMacosAppGroupBrowsers=true enableMacosAppGroupAiApps=true >"$status_config"

recovery_core_root="$tmp_dir/recovery-core-only"
mkdir -p "$recovery_core_root/bin" "$recovery_core_root/lib/terrapod"
cp "$terrapod" "$recovery_core_root/bin/terrapod"
chmod +x "$recovery_core_root/bin/terrapod"
ln -s terrapod "$recovery_core_root/bin/tpod"
cp "$repo_root/dot_local/lib/terrapod/config-toml.sh" "$recovery_core_root/lib/terrapod/config-toml.sh"

recovery_core_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="/usr/bin:/bin" \
    "$recovery_core_root/bin/tpod" status
)"
assert_contains "$recovery_core_status_output" "Config: $status_config (present)" "a recovery-core-only install reads the managed config"
assert_contains "$recovery_core_status_output" "Optional Editor Stack         : enabled" "a recovery-core-only install reports managed stack settings"

recovery_core_help_output="$(TERRAPOD_PROFILE=macos-terminal PATH="/usr/bin:/bin" "$recovery_core_root/bin/tpod" help)"
assert_contains "$recovery_core_help_output" "Terrapod - a small landing pod for your dotfiles" "a recovery-core-only install answers tpod help"

rm -f "$recovery_core_root/lib/terrapod/config-toml.sh"
if TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="/usr/bin:/bin" \
  "$recovery_core_root/bin/tpod" status >"$tmp_dir/missing-reader.out" 2>"$tmp_dir/missing-reader.err"; then
  fail "Terrapod fails when the managed config reader is missing"
fi
pass "Terrapod fails when the managed config reader is missing"

assert_contains \
  "$(cat "$tmp_dir/missing-reader.err")" \
  "managed config reader is missing: $recovery_core_root/bin/../lib/terrapod/config-toml.sh" \
  "Terrapod names the managed config reader it could not load"

macos_standard_brew_prefix="$tmp_dir/macos-standard-homebrew"
macos_status_path="$(homebrew_owned_status_doctor_path macos "$macos_standard_brew_prefix" zsh agy claude codex ghostty op)"
write_stub "$macos_status_path/uname" \
  'case "${1:-}" in' \
  '  -m) printf "%s\n" "arm64" ;;' \
  '  *) printf "%s\n" "Darwin" ;;' \
  'esac'
macos_terrapod="$(render_terrapod_with_homebrew_prefix macos-status /opt/homebrew "$macos_standard_brew_prefix")"

python3_path="$(PATH="$system_path" command -v python3 2>/dev/null || true)"
if [ -z "$python3_path" ]; then
  fail "Jetendard status/doctor tests require python3"
fi
ln -s "$python3_path" "$macos_status_path/python3"

jetendard_home="$tmp_dir/jetendard-home"
mkdir -p \
  "$jetendard_home/.local/state/terrapod/jetendard" \
  "$jetendard_home/Library/Fonts" \
  "$jetendard_home/.config/ghostty" \
  "$jetendard_home/.config/zed" \
  "$jetendard_home/Library/Application Support/orca/profiles/primary" \
  "$jetendard_home/Library/Application Support/orca/profiles/secondary"
cat >"$jetendard_home/.local/state/terrapod/jetendard/manifest.json" <<'JSON'
{
  "tag": "v1.0.0",
  "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "files": ["Jetendard-Regular.ttf"]
}
JSON
printf '%s\n' "test font" >"$jetendard_home/Library/Fonts/Jetendard-Regular.ttf"
printf '%s\n' "font-family = Jetendard" >"$jetendard_home/.config/ghostty/config"
cat >"$jetendard_home/.config/zed/settings.json" <<'JSONC'
{
  // Keep JSONC comments while validating both settings.
  "buffer_font_family": "Jetendard",
  "terminal": {
    "font_family": "Jetendard",
  },
}
JSONC
cat >"$jetendard_home/Library/Application Support/orca/profiles/primary/orca-data.json" <<'JSON'
{
  "settings": {
    "terminalFontFamily": "Jetendard"
  }
}
JSON
cat >"$jetendard_home/Library/Application Support/orca/profiles/secondary/orca-data.json" <<'JSON'
{
  "settings": {
    "terminalFontFamily": "Jetendard"
  }
}
JSON

if ! jetendard_status_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_SETTINGS_FILE="$tmp_dir/selection-settings" \
    HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
    /bin/sh "$macos_terrapod" status
)"; then
  fail "Terrapod status succeeds when Jetendard is installed"
fi
assert_contains "$jetendard_status_output" "Jetendard font                : installed" "Terrapod status reports installed Jetendard font files"
assert_file_contains "$tmp_dir/selection-settings" "status true true" "status passes the evaluated AI Tool Stack and launcher states to executable selection"

if ! jetendard_doctor_output="$(
  HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
    /bin/sh "$macos_terrapod" doctor
)"; then
  printf '%s\n' "Jetendard doctor output:" >&2
  printf '%s\n' "$jetendard_doctor_output" | sed 's/^/  /' >&2
  fail "Terrapod doctor succeeds when Jetendard files and app settings are ready"
fi
assert_contains "$jetendard_doctor_output" "ok - Jetendard font files: Jetendard v1.0.0 is installed (1 TTF files)." "Terrapod doctor validates Jetendard manifest-owned font files"
assert_contains "$jetendard_doctor_output" "ok - Ghostty font setting: Ghostty uses Jetendard." "Terrapod doctor validates the Ghostty font setting"
assert_contains "$jetendard_doctor_output" "ok - Zed font settings: Zed buffer and terminal use Jetendard." "Terrapod doctor validates the Zed font settings"
assert_contains "$jetendard_doctor_output" "ok - Orca font settings: Orca profiles use Jetendard." "Terrapod doctor validates all Orca profile font settings"
assert_contains "$jetendard_doctor_output" "ok - terminal-apps is enabled (Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR)" "Terrapod doctor reports an enabled macOS App Group from the managed setting schema"
assert_contains "$jetendard_doctor_output" "ok - monitoring is disabled" "Terrapod doctor accepts a disabled macOS App Group without probing its apps"
assert_not_contains "$jetendard_doctor_output" "macOS App Groups are not applicable" "Terrapod doctor applies macOS App Groups on macOS"

# The macOS command boundary uses the helper's PATH even when the caller's
# only available tools are bootstrap zsh and the config/font readers.
macos_restricted_path="$(status_doctor_path macos-restricted zsh)"
ln -s "$python3_path" "$macos_restricted_path/python3"
macos_restricted_output="$(
  HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_MANAGED_PATH="$macos_status_path" \
    TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_restricted_path" \
    /bin/sh "$macos_terrapod" doctor
)" || fail "macOS doctor accepts brew present only in the Managed Default PATH"
assert_contains "$macos_restricted_output" "ok - brew is available" \
  "macOS doctor consumes managed brew availability"
assert_not_contains "$macos_restricted_output" "apt is" "macOS does not require apt"
if HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_MANAGED_PATH="$macos_restricted_path" \
  TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
  /bin/sh "$macos_terrapod" doctor >"$tmp_dir/macos-managed-missing.out"; then
  fail "macOS doctor rejects brew present only on the invoking PATH"
fi
assert_file_contains "$tmp_dir/macos-managed-missing.out" "warn - brew is missing" \
  "macOS doctor fails for genuinely missing managed brew"

rm "$jetendard_home/Library/Fonts/Jetendard-Regular.ttf"
missing_jetendard_status_output="$(
  HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
    /bin/sh "$macos_terrapod" status
)"
assert_contains "$missing_jetendard_status_output" "Jetendard font                : missing" "Terrapod status reports a missing manifest-owned Jetendard font"

if HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
  /bin/sh "$macos_terrapod" doctor >"$tmp_dir/doctor-jetendard-missing.out" 2>"$tmp_dir/doctor-jetendard-missing.err"; then
  fail "Terrapod doctor fails when a manifest-owned Jetendard font is missing"
fi
missing_jetendard_doctor_output="$(cat "$tmp_dir/doctor-jetendard-missing.out")"
assert_contains "$missing_jetendard_doctor_output" "warn - Jetendard font files: Jetendard font: Jetendard manifest-owned font files are missing: Jetendard-Regular.ttf" "Terrapod doctor reports the missing manifest-owned Jetendard font"
assert_contains "$missing_jetendard_doctor_output" "Run 'tpod apply' to restore Jetendard." "Terrapod doctor guides Jetendard restoration"

printf '%s\n' "test font" >"$jetendard_home/Library/Fonts/Jetendard-Regular.ttf"
cat >"$jetendard_home/Library/Application Support/orca/profiles/secondary/orca-data.json" <<'JSON'
{
  "settings": {
    "terminalFontFamily": "Menlo"
  }
}
JSON
if HOME="$jetendard_home" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
  /bin/sh "$macos_terrapod" doctor >"$tmp_dir/doctor-orca-mismatch.out" 2>"$tmp_dir/doctor-orca-mismatch.err"; then
  fail "Terrapod doctor fails when an Orca profile font is mismatched"
fi
orca_mismatch_doctor_output="$(cat "$tmp_dir/doctor-orca-mismatch.out")"
assert_contains "$orca_mismatch_doctor_output" "$jetendard_home/Library/Application Support/orca/profiles/secondary/orca-data.json" "Terrapod doctor names the mismatched Orca profile"

macos_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" \
    /bin/sh "$macos_terrapod" status
)"

assert_contains "$macos_status_output" "Terrapod status" "Terrapod status prints a command heading"
assert_contains "$macos_status_output" "Profile: macOS Terminal Profile" "Terrapod status reports macOS Terminal Profile context"
assert_contains "$macos_status_output" "Config: $status_config (present)" "Terrapod status reports explicit config path"
assert_contains "$macos_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "Terrapod status reports enabled Optional Editor Stack state"
assert_contains "$macos_status_output" "GitHub CLI Extension Set      : missing (missing extensions: github/gh-stack)" "Terrapod status reports a missing GitHub CLI Extension Set member"
assert_contains "$macos_status_output" "Optional AI Tool Stack        : enabled (Antigravity CLI, Claude Code, Codex, and Grok Build TUI)" "Terrapod status reports enabled Optional AI Tool Stack tool state"
assert_contains "$macos_status_output" "Optional Development Workspace: enabled (development Zellij layouts)" "Terrapod status reports enabled Optional Development Workspace state"
assert_contains "$macos_status_output" "terminal-apps                 : enabled (Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR)" "Terrapod status reports enabled terminal-apps macOS App Group with its terminal fonts"
assert_contains "$macos_status_output" "automation                    : enabled (Hammerspoon, Karabiner-Elements, and Scroll Reverser)" "Terrapod status reports enabled automation macOS App Group"
assert_contains "$macos_status_output" "launcher                      : enabled (Raycast and 1Password CLI)" "Terrapod status reports enabled launcher macOS App Group"
assert_contains "$macos_status_output" "monitoring                    : disabled" "Terrapod status reports disabled monitoring macOS App Group"
assert_contains "$macos_status_output" "development-apps              : enabled (Zed, Orca ADE, OrbStack, and the Grok Build desktop app)" "Terrapod status lists Zed, Orca ADE, OrbStack, and the Grok Build desktop app in the enabled development-apps App Group"
assert_contains "$macos_status_output" "ai-apps                       : enabled (Claude, ChatGPT (including Codex), Gemini, Grok Bot, and Claude Duet)" "Terrapod status honors the restored true ai-apps selection"
assert_contains "$macos_status_output" "mobile-dev                    : enabled (Android Studio and Maestro)" "Terrapod status lists Android Studio and Maestro in the enabled mobile-dev App Group"
assert_not_contains "$macos_status_output" "chezmoi                       : available" "declared chezmoi availability belongs only to executable selection"
assert_contains "$macos_status_output" "brew                          : available" "Terrapod status reports macOS Bootstrap Package Manager availability"
assert_contains "$macos_status_output" "Warnings: none" "Terrapod status reports no warnings when enabled tools are present"
assert_not_contains "$macos_status_output" "Warning:" "Terrapod status emits no warning lines when enabled tools are present"
assert_no_ansi_escape "$help_output" "Terrapod help does not use setup ANSI presentation"
assert_no_rich_setup_emoji "$help_output" "Terrapod help does not use setup emoji presentation"
assert_no_ansi_escape "$macos_status_output" "Terrapod status does not use setup ANSI presentation"
assert_no_rich_setup_emoji "$macos_status_output" "Terrapod status does not use setup emoji presentation"
assert_no_routine_emoji "$macos_status_output" "captured Terrapod status has no routine emoji"

gh_extension_set_standard_brew_prefix="$tmp_dir/gh-extension-set-standard-homebrew"
gh_extension_set_path="$(homebrew_owned_status_doctor_path gh-extension-set "$gh_extension_set_standard_brew_prefix" zsh agy claude codex ghostty op)"
write_stub "$gh_extension_set_path/gh" \
  'if [ "${1:-}" = extension ] && [ "${2:-}" = list ]; then' \
  '  printf "%s\t%s\t%s\n" gh-stack github/gh-stack v0.1.1' \
  'fi'
gh_extension_set_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$gh_extension_set_path" \
    /bin/sh "$terrapod" status
)"
assert_contains "$gh_extension_set_status_output" "GitHub CLI Extension Set      : available (extensions available: github/gh-stack)" "Terrapod status reports an installed GitHub CLI Extension Set member"

status_marker_state="$tmp_dir/status-marker-state"
HOME="$tmp_dir/status-marker-home" XDG_STATE_HOME="$status_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write homebrew-core "Homebrew core install needs attention" "Run tpod apply after fixing the Homebrew bundle error."' \
  sh "$install_warnings_lib"

if ! status_marker_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" XDG_STATE_HOME="$status_marker_state" PATH="$macos_status_path" \
    /bin/sh "$terrapod" status
)"; then
  fail "Terrapod status exits successfully when install warning markers remain"
fi

assert_contains "$status_marker_output" "Install warnings              : present (homebrew-core)" "Terrapod status summarizes install warning marker presence"
assert_not_contains "$status_marker_output" "Run tpod apply after fixing the Homebrew bundle error." "Terrapod status does not expand install warning marker details"

rm -f "$fake_warning_calls"
if ! status_missing_lib_output="$(
  FAKE_INSTALL_WARNING_CALLS="$fake_warning_calls" TERRAPOD_INSTALL_WARNINGS_LIB="$tmp_dir/missing-install-warnings-lib" TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$fake_warning_bin:$macos_status_path" \
    /bin/sh "$terrapod" status
)"; then
  fail "Terrapod status exits successfully when the install warning library is unavailable"
fi
assert_contains "$status_missing_lib_output" "Install warnings              : none" "Terrapod status ignores PATH fake install warning helpers when the shared library is unavailable"
if [ -e "$fake_warning_calls" ]; then
  fail "Terrapod status does not execute PATH fake install warning helpers"
fi
pass "Terrapod status does not execute PATH fake install warning helpers"

tty_macos_status_output="$(
  run_command_in_pty xterm unset env TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$macos_status_path" /bin/sh "$terrapod" status
)"
assert_has_ansi_escape "$tty_macos_status_output" "TTY Terrapod status with config uses ANSI visual treatment"
assert_not_contains_colored_phrase "$tty_macos_status_output" "Profile: macOS Terminal Profile" "TTY Terrapod status keeps profile value out of the section style"
assert_not_contains_colored_phrase "$tty_macos_status_output" "Config: $status_config" "TTY Terrapod status keeps config path neutral"
assert_not_contains_colored_phrase "$tty_macos_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "TTY Terrapod status does not color optional-stack detail as one phrase"
assert_not_contains_colored_phrase "$tty_macos_status_output" "Optional AI Tool Stack        : enabled (Antigravity CLI, Claude Code, Codex, and Grok Build TUI)" "TTY Terrapod status does not color optional-stack tool list as one phrase"
assert_not_contains_colored_phrase "$tty_macos_status_output" "brew                          : available" "TTY Terrapod status does not color tool names with state words"

status_dotted_config="$tmp_dir/status-dotted.toml"
render_complete_config macos-terminal \
  enableDevelopmentWorkspace=true enableMacosAppGroupTerminalApps=true \
  enableMacosAppGroupDevelopmentApps=true enableMacosAppGroupMobileDev=true \
  enableMacosAppGroupBrowsers=true enableMacosAppGroupAiApps=true | sed '1d; s/^/data./' >"$status_dotted_config"

dotted_status_path="$(status_doctor_path dotted chezmoi git zsh mise brew nvim agy claude codex zellij)"

dotted_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_dotted_config" PATH="$dotted_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$dotted_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "Terrapod status reads root dotted data keys for effective editor stack state"
assert_contains "$dotted_status_output" "Optional AI Tool Stack        : enabled (Antigravity CLI, Claude Code, Codex, and Grok Build TUI)" "Terrapod status reads root dotted data keys for effective AI stack state"
assert_contains "$dotted_status_output" "terminal-apps                 : enabled (Ghostty, D2Coding, Hack Nerd Font, JetBrains Mono Nerd Font, and Noto Sans CJK KR)" "Terrapod status reads root dotted data keys for the terminal-apps App Group with its terminal fonts"
assert_contains "$dotted_status_output" "development-apps              : enabled (Zed, Orca ADE, OrbStack, and the Grok Build desktop app)" "Terrapod status reads root dotted data keys for Zed, Orca ADE, OrbStack, and the Grok Build desktop app in development-apps"
assert_contains "$dotted_status_output" "mobile-dev                    : enabled (Android Studio and Maestro)" "Terrapod status reads root dotted data keys for the mobile-dev App Group"
assert_contains "$dotted_status_output" "Warnings: none" "Terrapod status has no warnings for root dotted data keys when tools are present"

# --- terminal-apps description drift -----------------------------------------
# The Brewfile template is the source of truth for what the terminal-apps macOS
# App Group installs; the descriptions in `tpod status` and Terrapod Setup must
# keep naming every cask it declares.
terminal_apps_display_name() {
  case "$1" in
    ghostty) printf '%s\n' "Ghostty" ;;
    font-d2coding) printf '%s\n' "D2Coding" ;;
    font-hack-nerd-font) printf '%s\n' "Hack Nerd Font" ;;
    font-jetbrains-mono-nerd-font) printf '%s\n' "JetBrains Mono Nerd Font" ;;
    font-noto-sans-cjk-kr) printf '%s\n' "Noto Sans CJK KR" ;;
    *) return 1 ;;
  esac
}

# Reads the rendered terminal-apps Brewfile on stdin and prints every cask's
# display name. Fails on a cask the map above does not know, so a
# new cask cannot pass without its description being updated.
terminal_apps_display_names() {
  awk '/^cask "/ { split($0, parts, "\""); print parts[2] }' | while IFS= read -r cask_token; do
    terminal_apps_display_name "$cask_token" || {
      printf 'unknown terminal-apps cask: %s\n' "$cask_token" >&2
      return 1
    }
  done
}

: >"$tmp_dir/terminal-apps-chezmoi.toml"
terminal_apps_rendered="$(
  PATH="$system_path" chezmoi --config "$tmp_dir/terminal-apps-chezmoi.toml" --source "$repo_root" \
    execute-template --override-data '{"chezmoi":{"os":"darwin"},"enableMacosAppGroupTerminalApps":true}' \
    --file "$repo_root/Brewfile.macos-desktop-apps.tmpl"
)"
terminal_apps_names="$(printf '%s\n' "$terminal_apps_rendered" | terminal_apps_display_names)" \
  || fail "every terminal-apps Brewfile cask has a display name in the drift test map"
if [ -z "$terminal_apps_names" ]; then
  fail "the terminal-apps Brewfile block yields at least one cask"
fi
pass "the terminal-apps Brewfile block yields casks, all with a display name"

if unknown_cask_output="$(printf '%s\n' 'cask "ghostty"' 'cask "font-new-mystery"' \
  | terminal_apps_display_names 2>&1)"; then
  fail "the drift test rejects a terminal-apps cask its map does not know"
fi
assert_contains "$unknown_cask_output" "unknown terminal-apps cask: font-new-mystery" "the drift test rejects a terminal-apps cask its map does not know"

terminal_apps_status_line="$(printf '%s\n' "$macos_status_output" | grep '^ *terminal-apps ' || true)"
terminal_apps_dotted_status_line="$(printf '%s\n' "$dotted_status_output" | grep '^ *terminal-apps ' || true)"
terminal_apps_setup_line="$(printf '%s\n' "$setup_output_text" | awk 'found { print; exit } $0 ~ /^terminal-apps\r?$/ { found = 1 }')"
while IFS= read -r terminal_apps_name; do
  assert_contains "$terminal_apps_status_line" "$terminal_apps_name" "Terrapod status names $terminal_apps_name in the terminal-apps description"
  assert_contains "$terminal_apps_dotted_status_line" "$terminal_apps_name" "Terrapod status names $terminal_apps_name in the terminal-apps description for root dotted data keys"
  assert_contains "$terminal_apps_setup_line" "$terminal_apps_name" "Terrapod Setup names $terminal_apps_name in the terminal-apps explanation"
done <<EOF_NAMES
$terminal_apps_names
EOF_NAMES

status_ubuntu_config="$tmp_dir/status-ubuntu.toml"
status_ubuntu_os_release="$tmp_dir/status-ubuntu-os-release"
render_complete_config vps-shell >"$status_ubuntu_config"
write_os_release "$status_ubuntu_os_release" ubuntu 24.04 "Ubuntu 24.04 LTS"

ubuntu_status_path="$(status_doctor_path ubuntu chezmoi git zsh mise nvim zellij apt)"
write_linux_uname_stub "$ubuntu_status_path/uname"

ubuntu_status_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"
status_helper_stderr_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_STDERR='selection stderr' \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status 2>&1
)"
assert_first_occurrence_before "$status_helper_stderr_output" "Terrapod status" "selection stderr" "status keeps helper errors after its heading"

assert_contains "$ubuntu_status_output" "Profile: VPS Shell Profile" "Terrapod status reports VPS Shell Profile context on Ubuntu 24.04"
assert_contains "$ubuntu_status_output" "GitHub CLI Extension Set      : missing (gh is not installed)" "Terrapod status reports a missing gh executable for the GitHub CLI Extension Set on the VPS Shell Profile"
assert_contains "$ubuntu_status_output" "Optional Editor Stack         : disabled" "Terrapod status reports disabled Optional Editor Stack without treating nvim as missing"
assert_contains "$ubuntu_status_output" "Optional AI Tool Stack        : not applicable (VPS Shell Profile)" "Terrapod status reports the Optional AI Tool Stack as not applicable on the VPS Shell Profile"
assert_contains "$ubuntu_status_output" "Optional Development Workspace: disabled" "Terrapod status reports disabled Optional Development Workspace without missing-tool warnings"
assert_contains "$ubuntu_status_output" "macOS App Groups: not applicable for VPS Shell Profile" "Terrapod status omits macOS App Group details on VPS Shell Profile"
assert_contains "$ubuntu_status_output" "apt                           : available" "Terrapod status reports Ubuntu Bootstrap Package Manager availability"
assert_contains "$ubuntu_status_output" "Warning: missing key tools: brew" "Terrapod status warns when mandatory VPS Homebrew is missing"
assert_contains "$ubuntu_status_output" "brew                          : missing" "VPS Shell Profile always requires Homebrew"
assert_not_contains "$ubuntu_status_output" "missing tools: nvim" "Terrapod status distinguishes disabled Optional Editor Stack from missing tools"
assert_not_contains "$ubuntu_status_output" "missing tools: agy" "Terrapod status distinguishes disabled Optional AI Tool Stack from missing tools"
assert_not_contains "$ubuntu_status_output" "Jetendard" "Terrapod status excludes Jetendard validation from the VPS Shell Profile"

standard_brew_prefix="$tmp_dir/standard-homebrew"
vps_homebrew_terrapod="$(
  render_terrapod_with_homebrew_prefix vps /home/linuxbrew/.linuxbrew "$standard_brew_prefix"
)"
mac_homebrew_terrapod="$(
  render_terrapod_with_homebrew_prefix mac /opt/homebrew "$standard_brew_prefix"
)"
brew_owned_path="$(homebrew_owned_status_doctor_path owned "$standard_brew_prefix" zsh apt)"

set +e
brew_owned_status_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$brew_owned_path" /bin/sh "$vps_homebrew_terrapod" status
)"
brew_owned_status_status=$?
set -e

assert_status "$brew_owned_status_status" 0 "status succeeds when mandatory commands use Homebrew-owned symlinks"
assert_contains "$brew_owned_status_output" "Core Shell Stack source: Homebrew" "status reports Homebrew as Modern CLI Provider"
assert_contains "$brew_owned_status_output" "Executable selection: ready" "status accepts canonical executable selection"

mac_brew_owned_path="$(homebrew_owned_status_doctor_path mac-owned "$standard_brew_prefix" zsh agy claude codex)"
write_stub "$mac_brew_owned_path/uname" \
  'case "${1:-}" in' \
  '  -m) printf "%s\n" "arm64" ;;' \
  '  *) printf "%s\n" "Darwin" ;;' \
  'esac'
mac_brew_owned_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_config" PATH="$mac_brew_owned_path" \
    /bin/sh "$mac_homebrew_terrapod" status
)"
assert_contains "$mac_brew_owned_status_output" "Executable selection: ready" "macOS status accepts canonical executable selection"

missing_owned_path="$(homebrew_owned_status_doctor_path missing-owned "$standard_brew_prefix" zsh apt)"
rm "$missing_owned_path/rg"
missing_owned_status_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  failure - ripgrep is unavailable on PATH" \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$missing_owned_path" /bin/sh "$vps_homebrew_terrapod" status
)"
assert_contains "$missing_owned_status_output" "failure - ripgrep is unavailable on PATH" "status reports an unavailable declared command"

shadowed_home="$tmp_dir/shadowed-home"
shadowed_bin="$shadowed_home/.local/bin"
mkdir -p "$shadowed_bin"
write_stub "$shadowed_bin/chezmoi" 'exit 0'

set +e
shadowed_status_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  advisory - chezmoi resolves to $shadowed_home/.local/bin/chezmoi
             canonical: $standard_brew_prefix/bin/chezmoi
             Adjust PATH or remove the other installation manually, then rerun 'tpod doctor'." \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$shadowed_bin:$brew_owned_path" /bin/sh "$vps_homebrew_terrapod" status
)"
shadowed_status_status=$?
set -e

assert_contains "$shadowed_status_output" "advisory - chezmoi resolves to $shadowed_home/.local/bin/chezmoi" "status reports executable selection collisions"
assert_contains "$shadowed_status_output" "canonical: $standard_brew_prefix/bin/chezmoi" "status prints the expected canonical path"
assert_status "$shadowed_status_status" 0 "status remains informational for ownership collisions"

set +e
shadowed_doctor_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_GUIDANCE=present \
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  advisory - chezmoi resolves to $shadowed_home/.local/bin/chezmoi
             canonical: $standard_brew_prefix/bin/chezmoi
             Adjust PATH or remove the other installation manually, then rerun 'tpod doctor'." \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$shadowed_bin:$brew_owned_path" /bin/sh "$vps_homebrew_terrapod" doctor
)"
shadowed_doctor_status=$?
set -e

assert_status "$shadowed_doctor_status" 0 "doctor keeps executable shadowing advisory-only"
assert_contains "$shadowed_doctor_output" "advisory - chezmoi resolves to $shadowed_home/.local/bin/chezmoi" "doctor identifies the shadowed command"
assert_contains "$shadowed_doctor_output" "Adjust PATH or remove the other installation manually" "doctor provides provenance-neutral guidance"
assert_not_contains "$shadowed_doctor_output" "Guidance: none" "doctor does not contradict executable selection guidance"

wrong_prefix_path="$(homebrew_owned_status_doctor_path wrong-prefix "$standard_brew_prefix" zsh apt)"
write_stub "$wrong_prefix_path/brew" \
  'if [ "${1:-}" = "--prefix" ]; then printf "%s\n" "/wrong/homebrew"; fi' \
  'exit 0'
set +e
wrong_prefix_doctor_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$wrong_prefix_path" /bin/sh "$vps_homebrew_terrapod" doctor
)"
wrong_prefix_doctor_status=$?
set -e
assert_status "$wrong_prefix_doctor_status" 0 "doctor keeps a non-standard Homebrew prefix advisory-only"
assert_contains "$wrong_prefix_doctor_output" "warn - Homebrew prefix is /wrong/homebrew; expected $standard_brew_prefix" "doctor reports the expected standard Homebrew prefix as an advisory"

# --payloads is the only argument doctor takes, and it reaches the helper as
# the fifth positional argument. Nothing else may turn the listing on: apply
# and status print the summary line, which is the shape #237 settled on.
payloads_args_file="$tmp_dir/payloads-args"
payloads_path="$(homebrew_owned_status_doctor_path payloads "$standard_brew_prefix" zsh apt)"

: >"$payloads_args_file"
TERRAPOD_EXECUTABLE_SELECTION_ARGS_FILE="$payloads_args_file" \
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" \
  TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
  PATH="$payloads_path" /bin/sh "$vps_homebrew_terrapod" doctor >/dev/null 2>&1 || true
assert_file_contains "$payloads_args_file" "doctor false" \
  "doctor leaves the payload listing off by default"

: >"$payloads_args_file"
TERRAPOD_EXECUTABLE_SELECTION_ARGS_FILE="$payloads_args_file" \
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" \
  TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
  PATH="$payloads_path" /bin/sh "$vps_homebrew_terrapod" doctor --payloads >/dev/null 2>&1 || true
assert_file_contains "$payloads_args_file" "doctor true" \
  "doctor --payloads turns the payload listing on"

: >"$payloads_args_file"
TERRAPOD_EXECUTABLE_SELECTION_ARGS_FILE="$payloads_args_file" \
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" \
  TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
  PATH="$payloads_path" /bin/sh "$vps_homebrew_terrapod" status >/dev/null 2>&1 || true
assert_file_contains "$payloads_args_file" "status false" \
  "status never turns the payload listing on"

set +e
doctor_bad_flag_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" \
    TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" \
    PATH="$payloads_path" /bin/sh "$vps_homebrew_terrapod" doctor --verbose 2>&1
)"
doctor_bad_flag_status=$?
set -e
assert_status "$doctor_bad_flag_status" 64 "doctor rejects an unknown argument"
assert_contains "$doctor_bad_flag_output" "terrapod: doctor accepts only --payloads" \
  "doctor explains which argument it takes"

status_incomplete_vps_config="$tmp_dir/status-incomplete-vps.toml"
cat >"$status_incomplete_vps_config" <<'TOML'
[data]
profile = "vps-shell"
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = false
enableMacosAppGroupTerminalApps = false
enableMacosAppGroupAutomation = false
enableMacosAppGroupLauncher = false
enableMacosAppGroupMonitoring = false
TOML

if ! status_incomplete_vps_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_incomplete_vps_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"; then
  fail "Terrapod status exits successfully when managed setup config is incomplete"
fi

assert_contains "$status_incomplete_vps_output" "Config: $status_incomplete_vps_config (present; incomplete managed setup config)" "Terrapod status reports incomplete managed setup config in the Config section"
assert_contains "$status_incomplete_vps_output" "enableMacosAppGroupDevelopmentApps" "Terrapod status identifies missing managed setup keys even on VPS"
assert_contains "$status_incomplete_vps_output" "Run 'tpod setup' or 'tpod configure <minimal|development>' to complete the managed setup config." "Terrapod status guides incomplete config recovery with tpod setup or configure"

status_unsafe_multiline_config="$tmp_dir/status-unsafe-multiline.toml"
cat >"$status_unsafe_multiline_config" <<'TOML'
[data]
notes = """
profile = "vps-shell"
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = false
enableMacosAppGroupTerminalApps = false
enableMacosAppGroupAutomation = false
enableMacosAppGroupLauncher = false
enableMacosAppGroupMonitoring = false
enableMacosAppGroupDevelopmentApps = false
"""
TOML

if ! status_unsafe_multiline_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_unsafe_multiline_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"; then
  fail "Terrapod status exits successfully when managed setup config contains unsupported multiline strings"
fi

assert_contains "$status_unsafe_multiline_output" "Config: $status_unsafe_multiline_config (unsupported managed setup config)" "Terrapod status reports unsupported multiline config in the Config section"
assert_contains "$status_unsafe_multiline_output" "unsupported multiline string" "Terrapod status explains unsupported multiline config"
assert_not_contains "$status_unsafe_multiline_output" "Config: $status_unsafe_multiline_config (present)" "Terrapod status does not trust managed keys inside multiline strings"

# A Managed Setting value that is not a bare boolean is unsupported: chezmoi's
# templates would read the string "false" as on while tpod read it as off.
status_quoted_value_config="$tmp_dir/status-quoted-value.toml"
render_complete_config vps-shell | sed 's/^enableEditorStack = .*/enableEditorStack = "false"/' >"$status_quoted_value_config"

if ! status_quoted_value_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_quoted_value_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"; then
  fail "Terrapod status exits successfully when a Managed Setting value is quoted"
fi

assert_contains "$status_quoted_value_output" "Config: $status_quoted_value_config (unsupported managed setup config)" "Terrapod status reports a quoted Managed Setting value as unsupported managed setup config"
assert_contains "$status_quoted_value_output" "unsupported Managed Setting value for enableEditorStack in config; rewrite it as bare true or false before running Terrapod commands: $status_quoted_value_config" "Terrapod status names the quoted Managed Setting and says to rewrite it as a bare boolean"

# One status run reads the managed config a fixed number of times, not once
# per Managed Setting: an awk shim counts the passes that name the config. The
# complete macOS config is the widest case, since every Managed Setting applies.
counted_status_path="$tmp_dir/counted-status-path"
rm -rf "$counted_status_path"
cp -R "$dotted_status_path" "$counted_status_path"
rm -f "$counted_status_path/awk"
status_real_awk="$(command -v awk)"
cat >"$counted_status_path/awk" <<SH
#!/bin/sh
for arg do
  [ "\$arg" = "$status_dotted_config" ] && printf '%s\n' pass >>"$tmp_dir/status-awk-count"
done
exec "$status_real_awk" "\$@"
SH
chmod +x "$counted_status_path/awk"
: >"$tmp_dir/status-awk-count"
TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_dotted_config" PATH="$counted_status_path" \
  /bin/sh "$terrapod" status >/dev/null 2>&1 || true
status_config_reads="$(wc -l <"$tmp_dir/status-awk-count" | tr -d ' ')"
[ "$status_config_reads" -gt 0 ] || fail "the awk shim saw Terrapod status read the config"
# Four: the three unsupported-syntax checks and the one scan of the values.
[ "$status_config_reads" -le 4 ] ||
  fail "Terrapod status reads the managed config a fixed number of times, not once per key: $status_config_reads"
pass "Terrapod status reads the managed config $status_config_reads times"

status_unreadable_config="$tmp_dir/status-unreadable.toml"
render_complete_config vps-shell >"$status_unreadable_config"
chmod 000 "$status_unreadable_config"

if ! status_unreadable_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_unreadable_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"; then
  chmod 644 "$status_unreadable_config"
  fail "Terrapod status exits successfully when the managed setup config is unreadable"
fi
chmod 644 "$status_unreadable_config"

assert_contains "$status_unreadable_output" "Config: $status_unreadable_config (unreadable managed setup config)" "Terrapod status reports an unreadable managed setup config in the Config section"
assert_contains "$status_unreadable_output" "Fix the config path or permissions so it is a readable regular file." "Terrapod status gives path or permission guidance for unreadable config"
assert_not_contains "$status_unreadable_output" "Missing managed setup keys" "Terrapod status does not report missing managed setup keys for unreadable config"
assert_not_contains "$status_unreadable_output" "managed setup config is incomplete" "Terrapod status does not misreport unreadable config as incomplete managed setup keys"

core_missing_status_path="$(status_doctor_path core-missing-status chezmoi git zsh mise apt)"
write_linux_uname_stub "$core_missing_status_path/uname"

core_missing_status_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  failure - neovim is unavailable on PATH
  failure - zellij is unavailable on PATH" \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" PATH="$core_missing_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$core_missing_status_output" "Optional Editor Stack         : disabled" "Terrapod status keeps disabled Optional Editor Stack separate from missing core Neovim"
assert_contains "$core_missing_status_output" "Optional Development Workspace: disabled" "Terrapod status keeps disabled Optional Development Workspace separate from missing core Zellij"
assert_not_contains "$core_missing_status_output" "nvim                          : missing" "status does not judge Neovim a second time on the invoking PATH"
assert_not_contains "$core_missing_status_output" "zellij                        : missing" "status does not judge Zellij a second time on the invoking PATH"
assert_not_contains "$core_missing_status_output" "Warning: missing key tools: nvim, zellij" "Terrapod status leaves declared command readiness to executable selection"
assert_contains "$core_missing_status_output" "failure - neovim is unavailable on PATH" "executable selection reports missing Neovim"
assert_contains "$core_missing_status_output" "failure - zellij is unavailable on PATH" "executable selection reports missing Zellij"

status_missing_config="$tmp_dir/status-missing.toml"
cat >"$status_missing_config" <<'TOML'
[data]
enableEditorStack = true
enableAiCliTools = true
enableDevelopmentWorkspace = true
TOML

missing_status_path="$(status_doctor_path missing chezmoi git zsh mise nvim zellij apt)"
write_linux_uname_stub "$missing_status_path/uname"

missing_status_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_missing_config" PATH="$missing_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$missing_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "Terrapod status reports enabled Optional Editor Stack as rich config state"
assert_contains "$missing_status_output" "Optional AI Tool Stack        : not applicable (VPS Shell Profile)" "Terrapod status keeps a requested Optional AI Tool Stack not applicable on the VPS Shell Profile"
assert_contains "$missing_status_output" "Optional Development Workspace: enabled (development Zellij layouts)" "Terrapod status reports enabled Optional Development Workspace as layout state"
assert_contains "$missing_status_output" "brew                          : missing" "Ubuntu reports missing mandatory Homebrew"
assert_contains "$missing_status_output" "Warning: missing key tools: brew" "Ubuntu warns when mandatory Homebrew is missing"
assert_not_contains "$missing_status_output" "Warning: Optional AI Tool Stack is enabled but missing tools" "Terrapod status avoids duplicate enabled AI tool warnings"

status_shadow_config="$tmp_dir/status-shadow.toml"
render_complete_config vps-shell enableAiCliTools=true >"$status_shadow_config"

status_shadow_path="$(status_doctor_path shadow chezmoi git zsh mise nvim zellij apt brew agy claude codex)"
status_shadow_legacy="$tmp_dir/status-shadow-legacy"
mkdir -p "$status_shadow_legacy"
mv "$status_shadow_path/claude" "$status_shadow_legacy/claude"
write_stub "$status_shadow_path/brew" \
  'case "$1" in' \
  '  --prefix) prefix="${0%/*}"; printf "%s\n" "$prefix" ;;' \
  '  *) exit 0 ;;' \
  'esac'
write_linux_uname_stub "$status_shadow_path/uname"

status_shadow_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  advisory - claude-code resolves to $status_shadow_legacy/claude
             canonical: $tmp_dir/status-shadow-canonical/.local/bin/claude
             Adjust PATH or remove the other installation manually, then rerun 'tpod doctor'." \
    TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_shadow_config" PATH="$status_shadow_legacy:$status_shadow_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$status_shadow_output" "advisory - claude-code resolves to $status_shadow_legacy/claude" "Terrapod status reports a legacy Claude shadowing the Claude Code installer"

status_broken_prefix_path="$(status_doctor_path broken-prefix chezmoi git zsh mise nvim zellij apt brew agy claude codex)"
write_stub "$status_broken_prefix_path/brew" \
  'if [ "${1:-}" = "--prefix" ]; then exit 1; fi' \
  'exit 0'
write_linux_uname_stub "$status_broken_prefix_path/uname"

status_broken_prefix_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_shadow_config" PATH="$status_broken_prefix_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$status_broken_prefix_output" "Executable selection: ready" "Terrapod status delegates canonical executable checks to the selection helper"

status_workspace_bundle_config="$tmp_dir/status-workspace-bundle.toml"
cat >"$status_workspace_bundle_config" <<'TOML'
[data]
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = true
TOML

workspace_bundle_status_path="$(status_doctor_path workspace-bundle chezmoi git zsh mise nvim zellij apt)"
write_linux_uname_stub "$workspace_bundle_status_path/uname"

workspace_bundle_status_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_workspace_bundle_config" PATH="$workspace_bundle_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$workspace_bundle_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "Terrapod status treats Optional Development Workspace as enabling Optional Editor Stack"
assert_contains "$workspace_bundle_status_output" "Optional AI Tool Stack        : not applicable (VPS Shell Profile)" "Terrapod status keeps the workspace-implied Optional AI Tool Stack not applicable on the VPS Shell Profile"
assert_contains "$workspace_bundle_status_output" "Optional Development Workspace: enabled (development Zellij layouts)" "Terrapod status reports enabled Optional Development Workspace"
assert_not_contains "$workspace_bundle_status_output" "Warning: Optional AI Tool Stack is enabled but missing tools" "Terrapod status avoids duplicate optional tool warnings outside executable selection"

status_macos_workspace_config="$tmp_dir/status-macos-workspace.toml"
cat >"$status_macos_workspace_config" <<'TOML'
[data]
profile = "macos-terminal"
enableEditorStack = false
enableAiCliTools = false
enableDevelopmentWorkspace = true
TOML

macos_workspace_status_path="$(status_doctor_path macos-workspace chezmoi git zsh mise brew nvim zellij)"

macos_workspace_status_output="$(
  TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$status_macos_workspace_config" PATH="$macos_workspace_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$macos_workspace_status_output" "Optional Editor Stack         : enabled (rich Neovim configuration)" "macOS Terrapod status treats Optional Development Workspace as enabling Optional Editor Stack"
assert_contains "$macos_workspace_status_output" "Optional AI Tool Stack        : enabled (Antigravity CLI, Claude Code, Codex, and Grok Build TUI)" "macOS Terrapod status treats Optional Development Workspace as enabling Optional AI Tool Stack"

status_unsupported_os_release="$tmp_dir/status-unsupported-os-release"
write_os_release "$status_unsupported_os_release" debian 12 "Debian GNU/Linux 12"

unsupported_status_output="$(
  TERRAPOD_OS_RELEASE_FILE="$status_unsupported_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_ubuntu_config" PATH="$ubuntu_status_path" \
    /bin/sh "$terrapod" status
)"

assert_contains "$unsupported_status_output" "Profile: unsupported profile" "Terrapod status reports unsupported Linux as unsupported"
assert_contains "$unsupported_status_output" "Warning: unsupported Linux release: Debian GNU/Linux 12. Terrapod supports Ubuntu 24.04 for the VPS Shell Profile." "Terrapod status explains unsupported Linux"

doctor_config="$tmp_dir/doctor-ok.toml"
doctor_os_release="$tmp_dir/doctor-os-release"
render_complete_config vps-shell >"$doctor_config"
write_os_release "$doctor_os_release" ubuntu 24.04 "Ubuntu 24.04 LTS"

doctor_standard_brew_prefix="$standard_brew_prefix"
doctor_terrapod="$vps_homebrew_terrapod"
doctor_ok_path="$(homebrew_owned_status_doctor_path doctor-ok "$doctor_standard_brew_prefix" zsh apt)"

if ! doctor_ok_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_SETTINGS_FILE="$tmp_dir/selection-settings" \
    TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" \
    /bin/sh "$doctor_terrapod" doctor
)"; then
  fail "Terrapod doctor succeeds when VPS prerequisites are present and optional stacks are disabled"
fi
# Required package managers can be absent from the invoking PATH.
restricted_doctor_path="$(status_doctor_path restricted-doctor zsh)"
restricted_doctor_output="$(
  TERRAPOD_MANAGED_PATH="$doctor_ok_path" TERRAPOD_PROFILE=vps-shell \
    TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$restricted_doctor_path" \
    /bin/sh "$doctor_terrapod" doctor
)" || fail "doctor accepts required tools present only in the Managed Default PATH"
assert_contains "$restricted_doctor_output" "ok - apt is available" \
  "doctor judges apt in the helper's Managed Default PATH"
assert_contains "$restricted_doctor_output" "ok - brew is available" \
  "doctor judges brew in the helper's Managed Default PATH"

if TERRAPOD_MANAGED_PATH="$restricted_doctor_path" TERRAPOD_PROFILE=vps-shell \
  TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/vps-managed-missing.out"; then
  fail "VPS doctor rejects package managers present only on the invoking PATH"
fi
assert_file_contains "$tmp_dir/vps-managed-missing.out" "warn - apt is missing" \
  "VPS doctor checks apt in the managed PATH"
assert_file_contains "$tmp_dir/vps-managed-missing.out" "warn - brew is missing" \
  "VPS doctor checks brew in the managed PATH"
vps_managed_missing_status="$(
  TERRAPOD_MANAGED_PATH="$restricted_doctor_path" TERRAPOD_PROFILE=vps-shell \
    TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" \
    /bin/sh "$doctor_terrapod" status
)" || fail "status remains informational for missing managed package managers"
assert_contains "$vps_managed_missing_status" "apt                           : missing" \
  "status displays the same apt observation as doctor"
assert_contains "$vps_managed_missing_status" "Warning: missing key tools: apt, brew" \
  "status warnings reuse the displayed requirement observations"
no_bootstrap_zsh_path="$(status_doctor_path no-bootstrap-zsh apt brew)"
if TERRAPOD_MANAGED_PATH="$doctor_ok_path" TERRAPOD_PROFILE=vps-shell \
  TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$no_bootstrap_zsh_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/missing-bootstrap-zsh.out"; then
  fail "doctor requires bootstrap zsh even when managed zsh is available"
fi
assert_file_contains "$tmp_dir/missing-bootstrap-zsh.out" "warn - zsh is missing" \
  "missing bootstrap zsh is a failed requirement"
assert_file_contains "$tmp_dir/missing-bootstrap-zsh.out" "Install zsh and make it available on the invoking PATH" \
  "doctor explains how to restore the login PATH prerequisite"

doctor_helper_stderr_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_STDERR='selection stderr' \
    TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" \
    /bin/sh "$doctor_terrapod" doctor 2>&1
)"
assert_first_occurrence_before "$doctor_helper_stderr_output" "Terrapod doctor" "selection stderr" "doctor keeps helper errors after its heading"

assert_contains "$doctor_ok_output" "Terrapod doctor" "Terrapod doctor prints a command heading"
assert_contains "$doctor_ok_output" "ok - Profile is supported: VPS Shell Profile" "Terrapod doctor validates supported Ubuntu profile"
assert_contains "$doctor_ok_output" "Canonical executable selection: ready" "Terrapod doctor validates canonical executable selection"
assert_file_contains "$tmp_dir/selection-settings" "doctor false false" "doctor passes disabled and non-applicable evaluated settings to executable selection"
assert_contains "$doctor_ok_output" "ok - apt is available" "Terrapod doctor validates Ubuntu Bootstrap Package Manager availability"
assert_contains "$doctor_ok_output" "ok - Optional Editor Stack is disabled" "Terrapod doctor treats disabled Optional Editor Stack as valid"
assert_contains "$doctor_ok_output" "ok - Optional AI Tool Stack is not applicable for VPS Shell Profile" "Terrapod doctor reports the Optional AI Tool Stack as not applicable on the VPS Shell Profile"
assert_contains "$doctor_ok_output" "ok - brew is available" "VPS Shell Profile doctor always requires Homebrew"
assert_contains "$doctor_ok_output" "ok - Optional Development Workspace is disabled" "Terrapod doctor treats disabled Optional Development Workspace as valid"
assert_contains "$doctor_ok_output" "macOS App Groups: not applicable for VPS Shell Profile" "Terrapod doctor reports macOS App Groups as not applicable on VPS"
assert_contains "$doctor_ok_output" "Guidance: none" "Terrapod doctor prints no guidance when checks pass"
assert_not_contains "$doctor_ok_output" "Jetendard" "Terrapod doctor excludes Jetendard validation from the VPS Shell Profile"
assert_no_ansi_escape "$doctor_ok_output" "captured Terrapod doctor is plain without ANSI escapes"
assert_no_routine_emoji "$doctor_ok_output" "captured Terrapod doctor has no routine emoji"

doctor_display_only_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT='advisory - display-only text without a guidance result' \
    TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" \
    /bin/sh "$doctor_terrapod" doctor
)"
assert_contains "$doctor_display_only_output" "Guidance: none" "doctor uses the helper guidance result instead of parsing its display text"

doctor_ai_shadow_path="$(homebrew_owned_status_doctor_path doctor-ai-shadow "$doctor_standard_brew_prefix" zsh apt agy claude codex)"
doctor_ai_shadow_legacy="$tmp_dir/doctor-ai-shadow-legacy"
mkdir -p "$doctor_ai_shadow_legacy"
mv "$doctor_ai_shadow_path/claude" "$doctor_ai_shadow_legacy/claude"

if ! doctor_shadow_output="$(
  TERRAPOD_EXECUTABLE_SELECTION_GUIDANCE=present \
  TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  advisory - claude-code resolves to $doctor_ai_shadow_legacy/claude
             canonical: $tmp_dir/doctor-ai-shadow-canonical/.local/bin/claude
             Adjust PATH or remove the other installation manually, then rerun 'tpod doctor'." \
    TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_shadow_config" PATH="$doctor_ai_shadow_legacy:$doctor_ai_shadow_path" \
    /bin/sh "$doctor_terrapod" doctor
)"; then
  fail "Terrapod doctor keeps legacy AI CLI shadowing as a non-fatal warning"
fi

assert_contains "$doctor_shadow_output" "ok - brew is available" "enabled Ubuntu Optional AI Tool Stack doctor requires Homebrew"
assert_contains "$doctor_shadow_output" "advisory - claude-code resolves to $doctor_ai_shadow_legacy/claude" "Terrapod doctor reports a legacy Claude shadowing the Claude Code installer"
assert_contains "$doctor_shadow_output" "Adjust PATH or remove the other installation manually" "Terrapod doctor gives provenance-neutral cleanup guidance"

if ! TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_shadow_config" PATH="$status_broken_prefix_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-broken-prefix.out" 2>"$tmp_dir/doctor-broken-prefix.err"; then
  fail "Terrapod doctor keeps an unresolved Homebrew prefix advisory-only when package readiness passes"
fi

doctor_broken_prefix_output="$(cat "$tmp_dir/doctor-broken-prefix.out")"
assert_contains "$doctor_broken_prefix_output" "warn - Homebrew prefix cannot be resolved" "Terrapod doctor reports an unusable Homebrew prefix"
assert_contains "$doctor_broken_prefix_output" "Review Homebrew configuration and PATH manually, then rerun tpod doctor." "Terrapod doctor gives advisory Homebrew prefix guidance"

tty_doctor_output="$(
  run_command_in_pty xterm unset env TERRAPOD_PROFILE= TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path" /bin/sh "$doctor_terrapod" doctor
)"
assert_has_ansi_escape "$tty_doctor_output" "TTY Terrapod doctor uses ANSI visual treatment"

doctor_missing_key_path="$(status_doctor_path doctor-missing-key git zsh mise nvim zellij apt)"
write_linux_uname_stub "$doctor_missing_key_path/uname"

if TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  failure - chezmoi is not installed through Homebrew" \
  TERRAPOD_EXECUTABLE_SELECTION_STATUS=1 \
  TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_missing_key_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-missing-key.out" 2>"$tmp_dir/doctor-missing-key.err"; then
  fail "Terrapod doctor fails when a required key tool is missing"
fi

doctor_missing_key_output="$(cat "$tmp_dir/doctor-missing-key.out")"

assert_contains "$doctor_missing_key_output" "failure - chezmoi is not installed through Homebrew" "Terrapod doctor warns when required chezmoi is missing"
assert_contains "$doctor_missing_key_output" "Run tpod apply to install missing canonical packages" "Terrapod doctor gives actionable guidance for missing declared packages"

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_incomplete_vps_config" PATH="$doctor_ok_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-incomplete-config.out" 2>"$tmp_dir/doctor-incomplete-config.err"; then
  fail "Terrapod doctor fails when managed setup config is incomplete"
fi

doctor_incomplete_config_output="$(cat "$tmp_dir/doctor-incomplete-config.out")"

assert_contains "$doctor_incomplete_config_output" "warn - managed setup config is incomplete" "Terrapod doctor marks incomplete managed setup config as a failed check"
assert_contains "$doctor_incomplete_config_output" "enableMacosAppGroupDevelopmentApps" "Terrapod doctor reports missing managed setup keys even on VPS"
assert_contains "$doctor_incomplete_config_output" "Run 'tpod setup' or 'tpod configure <minimal|development>' to complete the managed setup config." "Terrapod doctor guides incomplete config recovery with tpod setup or configure"

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_unsafe_multiline_config" PATH="$doctor_ok_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-unsafe-multiline.out" 2>"$tmp_dir/doctor-unsafe-multiline.err"; then
  fail "Terrapod doctor fails when managed setup config contains unsupported multiline strings"
fi

doctor_unsafe_multiline_output="$(cat "$tmp_dir/doctor-unsafe-multiline.out")"

assert_contains "$doctor_unsafe_multiline_output" "warn - unsupported multiline string" "Terrapod doctor warns for unsupported multiline config"
assert_not_contains "$doctor_unsafe_multiline_output" "Managed setup config is complete" "Terrapod doctor does not trust managed keys inside multiline strings"

doctor_unreadable_config="$tmp_dir/doctor-unreadable.toml"
render_complete_config vps-shell >"$doctor_unreadable_config"
chmod 000 "$doctor_unreadable_config"

if TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_unreadable_config" PATH="$doctor_ok_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-unreadable.out" 2>"$tmp_dir/doctor-unreadable.err"; then
  chmod 644 "$doctor_unreadable_config"
  fail "Terrapod doctor fails when the managed setup config is unreadable"
fi
chmod 644 "$doctor_unreadable_config"

doctor_unreadable_output="$(cat "$tmp_dir/doctor-unreadable.out")"

assert_contains "$doctor_unreadable_output" "warn - config path is not a readable regular file: $doctor_unreadable_config" "Terrapod doctor reports unreadable config as a failed check"
assert_contains "$doctor_unreadable_output" "Fix the config path or permissions so it is a readable regular file." "Terrapod doctor gives path or permission guidance for unreadable config"
assert_not_contains "$doctor_unreadable_output" "managed setup config is incomplete" "Terrapod doctor does not misreport unreadable config as incomplete managed setup keys"

doctor_missing_core_path="$(status_doctor_path doctor-missing-core chezmoi git zsh mise apt)"
write_linux_uname_stub "$doctor_missing_core_path/uname"

if TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  failure - neovim is unavailable on PATH
  failure - zellij is unavailable on PATH" \
  TERRAPOD_EXECUTABLE_SELECTION_STATUS=1 \
  TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_missing_core_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-missing-core.out" 2>"$tmp_dir/doctor-missing-core.err"; then
  fail "Terrapod doctor fails when Core Shell Stack Neovim or Zellij is missing"
fi

doctor_missing_core_output="$(cat "$tmp_dir/doctor-missing-core.out")"

assert_contains "$doctor_missing_core_output" "failure - neovim is unavailable on PATH" "Terrapod doctor warns when plain Neovim is missing even if Optional Editor Stack is disabled"
assert_contains "$doctor_missing_core_output" "failure - zellij is unavailable on PATH" "Terrapod doctor warns when Zellij is missing even if Optional Development Workspace is disabled"
assert_contains "$doctor_missing_core_output" "ok - Optional Editor Stack is disabled" "Terrapod doctor keeps disabled Optional Editor Stack separate from missing core Neovim"
assert_contains "$doctor_missing_core_output" "ok - Optional Development Workspace is disabled" "Terrapod doctor keeps disabled Optional Development Workspace separate from missing core Zellij"

doctor_missing_config="$tmp_dir/doctor-missing.toml"
cat >"$doctor_missing_config" <<'TOML'
[data]
enableEditorStack = true
enableAiCliTools = true
enableDevelopmentWorkspace = true
TOML

doctor_missing_path="$(status_doctor_path doctor-missing chezmoi git zsh mise nvim zellij apt)"
write_linux_uname_stub "$doctor_missing_path/uname"

if TERRAPOD_EXECUTABLE_SELECTION_OUTPUT="  failure - antigravity-cli is not installed through Homebrew Cask
  failure - claude-code is not installed through the Claude Code installer
  failure - codex is not installed through Homebrew Cask" \
  TERRAPOD_EXECUTABLE_SELECTION_STATUS=1 \
  TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_missing_config" PATH="$doctor_missing_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-missing.out" 2>"$tmp_dir/doctor-missing.err"; then
  fail "Terrapod doctor fails when enabled optional stack tools are missing"
fi

doctor_missing_output="$(cat "$tmp_dir/doctor-missing.out")"

assert_contains "$doctor_missing_output" "ok - Optional Editor Stack is enabled (rich Neovim configuration)" "Terrapod doctor reports enabled Optional Editor Stack as rich config state"
assert_contains "$doctor_missing_output" "failure - antigravity-cli is not installed through Homebrew Cask" "Terrapod doctor warns about missing enabled AI tools"
assert_contains "$doctor_missing_output" "ok - Optional Development Workspace is enabled (development Zellij layouts)" "Terrapod doctor reports enabled Optional Development Workspace as layout state"
assert_contains "$doctor_missing_output" "Run tpod apply to install missing canonical packages" "Terrapod doctor gives actionable missing optional-stack guidance with tpod"
assert_not_contains "$doctor_missing_output" "Run terrapod chezmoi -- apply" "Terrapod doctor avoids old optional-stack guidance command"

doctor_unsupported_os_release="$tmp_dir/doctor-unsupported-os-release"
write_os_release "$doctor_unsupported_os_release" debian 12 "Debian GNU/Linux 12"

doctor_unsupported_path="$(status_doctor_path doctor-unsupported chezmoi git zsh mise nvim zellij apt)"
write_linux_uname_stub "$doctor_unsupported_path/uname"

if TERRAPOD_OS_RELEASE_FILE="$doctor_unsupported_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_unsupported_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-unsupported.out" 2>"$tmp_dir/doctor-unsupported.err"; then
  fail "Terrapod doctor fails on unsupported Linux"
fi

doctor_unsupported_output="$(cat "$tmp_dir/doctor-unsupported.out")"
assert_contains "$doctor_unsupported_output" "warn - unsupported Linux release: Debian GNU/Linux 12. Terrapod supports Ubuntu 24.04 for the VPS Shell Profile." "Terrapod doctor explains unsupported Linux"

doctor_marker_state="$tmp_dir/doctor-marker-state"
HOME="$tmp_dir/doctor-marker-home" XDG_STATE_HOME="$doctor_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write ubuntu-bootstrap "Ubuntu bootstrap needs attention" "Review APT output, fix package repository access, then rerun tpod apply."' \
  sh "$install_warnings_lib"
HOME="$tmp_dir/doctor-marker-home" XDG_STATE_HOME="$doctor_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write homebrew-desktop-apps "Homebrew desktop app install needs attention" "Review Homebrew cask output for failed casks: ghostty, raycast; App Groups: terminal-apps, launcher, fix app installation access, then rerun tpod apply."' \
  sh "$install_warnings_lib"
doctor_marker_file="$doctor_marker_state/terrapod/install-warnings/ubuntu-bootstrap"
doctor_marker_before="$(cat "$doctor_marker_file")"

if TERRAPOD_INSTALL_WARNINGS_LIB="$install_warnings_lib" TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" \
  TERRAPOD_CHEZMOI_CONFIG="$doctor_config" XDG_STATE_HOME="$doctor_marker_state" PATH="$doctor_ok_path" \
  /bin/sh "$doctor_terrapod" doctor >"$tmp_dir/doctor-marker.out" 2>"$tmp_dir/doctor-marker.err"; then
  fail "Terrapod doctor fails when unresolved install warning markers remain"
fi

doctor_marker_output="$(cat "$tmp_dir/doctor-marker.out")"
doctor_marker_after="$(cat "$doctor_marker_file")"

assert_contains "$doctor_marker_output" "warn - install warning marker remains: ubuntu-bootstrap" "Terrapod doctor reports install warning marker categories"
assert_contains "$doctor_marker_output" "warn - install warning marker remains: homebrew-desktop-apps" "Terrapod doctor reports homebrew desktop app warning marker categories"
assert_contains "$doctor_marker_output" "Summary: Ubuntu bootstrap needs attention" "Terrapod doctor reports install warning marker summary"
assert_contains "$doctor_marker_output" "Summary: Homebrew desktop app install needs attention" "Terrapod doctor reports homebrew desktop app warning marker summary"
assert_contains "$doctor_marker_output" "Guidance: Review APT output, fix package repository access, then rerun tpod apply." "Terrapod doctor reports install warning marker guidance"
assert_contains "$doctor_marker_output" "Guidance: Review Homebrew cask output for failed casks: ghostty, raycast; App Groups: terminal-apps, launcher, fix app installation access, then rerun tpod apply." "Terrapod doctor reports homebrew desktop app cask and App Group guidance"
assert_contains "$doctor_marker_output" "Updated: " "Terrapod doctor reports install warning marker updated_at"
if [ "$doctor_marker_after" != "$doctor_marker_before" ]; then
  fail "Terrapod doctor is read-only for install warning markers"
fi
pass "Terrapod doctor is read-only for install warning markers"

warning_reader_fixture="$repo_root/tests/lib/install-warning-reader-fixture.sh"
for read_mode in fail delete replace; do
  observation_state="$tmp_dir/doctor-observation-$read_mode"
  XDG_STATE_HOME="$observation_state" sh -c \
    '. "$1"; terrapod_install_warning_write homebrew-core "captured summary" "captured guidance"' \
    sh "$install_warnings_lib"
  observation_status=0
  observation_output="$(
    TERRAPOD_TEST_WARNING_LIB="$install_warnings_lib" TERRAPOD_TEST_WARNING_READ_MODE="$read_mode" \
      TERRAPOD_INSTALL_WARNINGS_LIB="$warning_reader_fixture" TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" \
      TERRAPOD_CHEZMOI_CONFIG="$doctor_config" XDG_STATE_HOME="$observation_state" PATH="$doctor_ok_path:/usr/bin:/bin" \
      /bin/sh "$doctor_terrapod" doctor
  )" || observation_status=$?
  assert_status "$observation_status" 1 "doctor retains its warning exit policy after $read_mode"
  assert_contains "$observation_output" "warn - install warning marker remains: homebrew-core" \
    "doctor retains the warning category after $read_mode"
  if [ "$read_mode" = replace ]; then
    assert_contains "$observation_output" "Summary: captured summary" "doctor renders the captured summary after replacement"
    assert_contains "$observation_output" "Guidance: captured guidance" "doctor renders guidance from the same captured version"
    assert_not_contains "$observation_output" "replacement guidance" "doctor never rereads fields after capture"
    current_summary="$(XDG_STATE_HOME="$observation_state" sh -c \
      '. "$1"; terrapod_install_warning_value homebrew-core summary' sh "$install_warnings_lib")"
    assert_equals "$current_summary" "replacement summary" "doctor observation interleaves a real atomic replacement"
  else
    assert_contains "$observation_output" "Summary: unknown" "doctor renders an unreadable summary after $read_mode"
    assert_contains "$observation_output" "Guidance: unknown" "doctor renders unreadable guidance after $read_mode"
    assert_contains "$observation_output" "Updated: unknown" "doctor renders an unreadable timestamp after $read_mode"
    assert_not_contains "$observation_output" "No install warning markers remain" "doctor never reports a clean state after $read_mode"
  fi
done

rm -f "$fake_warning_calls"
if ! doctor_missing_lib_output="$(
  FAKE_INSTALL_WARNING_CALLS="$fake_warning_calls" TERRAPOD_INSTALL_WARNINGS_LIB="$tmp_dir/missing-install-warnings-lib" TERRAPOD_OS_RELEASE_FILE="$doctor_os_release" TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_ok_path:$fake_warning_bin" \
    /bin/sh "$doctor_terrapod" doctor
)"; then
  fail "Terrapod doctor succeeds when the install warning library is unavailable and no other checks fail"
fi
assert_contains "$doctor_missing_lib_output" "ok - No install warning marker reader is installed" "Terrapod doctor reports unavailable marker reader without using PATH fake helpers"
assert_not_contains "$doctor_missing_lib_output" "spoofed" "Terrapod doctor does not trust PATH fake install warning helper output"
if [ -e "$fake_warning_calls" ]; then
  fail "Terrapod doctor does not execute PATH fake install warning helpers"
fi
pass "Terrapod doctor does not execute PATH fake install warning helpers"

doctor_broad_upgrade_calls="$tmp_dir/doctor-broad-upgrade.calls"
rm -f "$doctor_broad_upgrade_calls"
doctor_broad_upgrade_path="$(status_doctor_path doctor-broad-upgrade chezmoi git zsh nvim agy claude codex zellij)"
for command_name in apt sudo mise npm curl; do
  write_failing_command_stub "$doctor_broad_upgrade_path/$command_name" "$doctor_broad_upgrade_calls"
done
write_stub "$doctor_broad_upgrade_path/brew" \
  'if [ "${1:-}" = "--prefix" ]; then printf "%s\n" "/opt/homebrew"; exit 0; fi' \
  'printf "%s\n" "$0 $*" >>"'"$doctor_broad_upgrade_calls"'"' \
  'exit 1'
write_stub "$doctor_broad_upgrade_path/uname" 'printf "%s\n" "Darwin"'

if TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_broad_upgrade_path" \
  /bin/sh "$terrapod" status >/dev/null 2>/dev/null; then
  :
fi

if TERRAPOD_PROFILE=macos-terminal TERRAPOD_CHEZMOI_CONFIG="$doctor_config" PATH="$doctor_broad_upgrade_path" \
  /bin/sh "$terrapod" doctor >/dev/null 2>/dev/null; then
  :
fi

if [ -e "$doctor_broad_upgrade_calls" ]; then
  printf '%s\n' "unexpected broad upgrade command calls from status/doctor:" >&2
  sed 's/^/  /' "$doctor_broad_upgrade_calls" >&2
  fail "Terrapod status and doctor do not call brew, apt, sudo, mise, npm, or curl"
fi

pass "Terrapod status and doctor do not call brew, apt, sudo, mise, npm, or curl"

export CHEZMOI_CALL_FILE="$tmp_dir/chezmoi-update.args"
export CHEZMOI_INVOKED_FILE="$tmp_dir/chezmoi-update.invoked"
export BROAD_UPGRADE_CALL_FILE="$tmp_dir/broad-upgrade.calls"

write_stub "$tmp_dir/bin/chezmoi" \
  'printf "%s\n" invoked >"$CHEZMOI_INVOKED_FILE"' \
  ': >"$CHEZMOI_CALL_FILE"' \
  'for arg do' \
  '  printf "%s\n" "$arg" >>"$CHEZMOI_CALL_FILE"' \
  'done' \
  'exit 0'

write_stub "$tmp_dir/bin/brew" \
  'printf "%s\n" "brew $*" >>"$BROAD_UPGRADE_CALL_FILE"' \
  'exit 90'

write_stub "$tmp_dir/bin/apt" \
  'printf "%s\n" "apt $*" >>"$BROAD_UPGRADE_CALL_FILE"' \
  'exit 90'

write_stub "$tmp_dir/bin/sudo" \
  'printf "%s\n" "sudo $*" >>"$BROAD_UPGRADE_CALL_FILE"' \
  'exit 90'

write_stub "$tmp_dir/bin/mise" \
  'printf "%s\n" "mise $*" >>"$BROAD_UPGRADE_CALL_FILE"' \
  'exit 90'

write_stub "$tmp_dir/bin/npm" \
  'printf "%s\n" "npm $*" >>"$BROAD_UPGRADE_CALL_FILE"' \
  'exit 90'

write_stub "$tmp_dir/bin/uname" \
  'printf "%s\n" "Darwin"'

update_home="$tmp_dir/update-home"
update_xdg="$tmp_dir/update-xdg"
update_config="$update_xdg/chezmoi/chezmoi.toml"
mkdir -p "$update_home" "$(dirname "$update_config")"
update_handoff_file="$tmp_dir/update-handoff.args"
mkdir -p "$update_home/.local/bin"
write_stub "$update_home/.local/bin/tpod" \
  'printf "%s\n" "$*" >"'"$update_handoff_file"'"' \
  'exit 0'

render_complete_config macos-terminal enableEditorStack=true >"$update_config"

if ! HOME="$update_home" XDG_CONFIG_HOME="$update_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update.out" 2>"$tmp_dir/update.err"; then
  printf '%s\n' "update stdout:" >&2
  sed 's/^/  /' "$tmp_dir/update.out" >&2
  printf '%s\n' "update stderr:" >&2
  sed 's/^/  /' "$tmp_dir/update.err" >&2
  fail "Terrapod update runs successfully"
fi

update_output="$(cat "$tmp_dir/update.out")"

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "Terrapod update delegates source update semantics to chezmoi update" \
  update --exclude scripts

assert_line "$(cat "$update_handoff_file")" "apply" "Terrapod update hands off to refreshed installed tpod apply"

assert_contains \
  "$update_output" \
  "Terrapod update" \
  "Terrapod update prints command context"

assert_contains \
  "$update_output" \
  "Profile: macOS Terminal Profile" \
  "Terrapod update prints profile context"

assert_contains \
  "$update_output" \
  "Config: $update_config (present)" \
  "Terrapod update prints managed config context"

assert_contains \
  "$update_output" \
  "Delegating source update to: chezmoi update --exclude scripts" \
  "Terrapod update explains the delegated command"

assert_no_ansi_escape "$update_output" "captured Terrapod update is plain without ANSI escapes"
assert_no_routine_emoji "$update_output" "captured Terrapod update has no routine emoji"

tty_update_output="$(
  run_command_in_pty xterm unset env HOME="$update_home" XDG_CONFIG_HOME="$update_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" sh "$terrapod" update
)"
assert_has_ansi_escape "$tty_update_output" "TTY Terrapod update uses ANSI visual treatment"
assert_not_contains_colored_phrase "$tty_update_output" "Delegating source update to: chezmoi update --exclude scripts" "TTY Terrapod update keeps delegated command text neutral"

if [ -e "$BROAD_UPGRADE_CALL_FILE" ]; then
  printf '%s\n' "unexpected broad upgrade command calls:" >&2
  sed 's/^/  /' "$BROAD_UPGRADE_CALL_FILE" >&2
  fail "Terrapod update does not call brew, apt, sudo, mise, or npm upgrade flows"
fi

pass "Terrapod update does not call brew, apt, sudo, mise, or npm upgrade flows"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if TERRAPOD_PROFILE=vps-shell TERRAPOD_CHEZMOI_CONFIG="$status_incomplete_vps_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update-incomplete.out" 2>"$tmp_dir/update-incomplete.err"; then
  fail "Terrapod update fails before chezmoi update when managed setup config is incomplete"
fi

update_incomplete_output="$(cat "$tmp_dir/update-incomplete.out")"
update_incomplete_error="$(cat "$tmp_dir/update-incomplete.err")"

assert_contains "$update_incomplete_output" "Config: $status_incomplete_vps_config (present; incomplete managed setup config)" "Terrapod update reports incomplete managed setup config in the Config section"
assert_not_contains "$update_incomplete_output" "Delegating source update to:" "Terrapod update does not announce delegation when managed setup config is incomplete"
assert_contains "$update_incomplete_error" "managed setup config is incomplete" "Terrapod update explains incomplete managed setup config"
assert_contains "$update_incomplete_error" "enableMacosAppGroupDevelopmentApps" "Terrapod update reports missing managed setup keys even on VPS"
assert_contains "$update_incomplete_error" "Run 'tpod setup' or 'tpod configure <minimal|development>' to complete the managed setup config." "Terrapod update guides incomplete config recovery with tpod setup or configure"

if [ -e "$CHEZMOI_INVOKED_FILE" ]; then
  fail "Terrapod update rejects incomplete config before calling chezmoi update"
fi

if [ -e "$CHEZMOI_CALL_FILE" ]; then
  fail "Terrapod update rejects incomplete config before recording chezmoi update arguments"
fi

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if TERRAPOD_PROFILE=vps-shell TERRAPOD_CHEZMOI_CONFIG="$status_unsafe_multiline_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update-unsafe-multiline.out" 2>"$tmp_dir/update-unsafe-multiline.err"; then
  fail "Terrapod update fails before chezmoi update when managed setup config contains unsupported multiline strings"
fi

update_unsafe_multiline_output="$(cat "$tmp_dir/update-unsafe-multiline.out")"
update_unsafe_multiline_error="$(cat "$tmp_dir/update-unsafe-multiline.err")"

assert_contains "$update_unsafe_multiline_output" "Config: $status_unsafe_multiline_config (unsupported managed setup config)" "Terrapod update reports unsupported multiline config in the Config section"
assert_not_contains "$update_unsafe_multiline_output" "Delegating source update to:" "Terrapod update does not announce delegation when managed setup config contains unsupported multiline strings"
assert_contains "$update_unsafe_multiline_error" "unsupported multiline string" "Terrapod update explains unsupported multiline config"

if [ -e "$CHEZMOI_INVOKED_FILE" ]; then
  fail "Terrapod update rejects unsupported multiline config before calling chezmoi update"
fi

if [ -e "$CHEZMOI_CALL_FILE" ]; then
  fail "Terrapod update rejects unsupported multiline config before recording chezmoi update arguments"
fi

override_config="$tmp_dir/override-chezmoi.toml"

render_complete_config macos-terminal enableAiCliTools=true >"$override_config"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if ! HOME="$update_home" XDG_CONFIG_HOME="$update_xdg" TERRAPOD_CHEZMOI_CONFIG="$override_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update-override.out" 2>"$tmp_dir/update-override.err"; then
  printf '%s\n' "override update stdout:" >&2
  sed 's/^/  /' "$tmp_dir/update-override.out" >&2
  printf '%s\n' "override update stderr:" >&2
  sed 's/^/  /' "$tmp_dir/update-override.err" >&2
  fail "Terrapod update runs successfully with an explicit config override"
fi

override_update_output="$(cat "$tmp_dir/update-override.out")"

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "Terrapod update passes explicit config overrides to chezmoi update" \
  --config "$override_config" update --exclude scripts

assert_contains \
  "$override_update_output" \
  "Config: $override_config (present)" \
  "Terrapod update prints explicit config override context"

assert_contains \
  "$override_update_output" \
  "Delegating source update to: chezmoi --config $override_config update --exclude scripts" \
  "Terrapod update explains delegated explicit config command"

if [ -e "$BROAD_UPGRADE_CALL_FILE" ]; then
  printf '%s\n' "unexpected broad upgrade command calls with explicit config override:" >&2
  sed 's/^/  /' "$BROAD_UPGRADE_CALL_FILE" >&2
  fail "Terrapod update with explicit config override does not call broad upgrade flows"
fi

pass "Terrapod update with explicit config override does not call broad upgrade flows"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if HOME="$update_home" XDG_CONFIG_HOME="$update_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update --aggressive >"$tmp_dir/update-extra.out" 2>"$tmp_dir/update-extra.err"; then
  fail "Terrapod update rejects extra arguments"
fi

update_extra_error="$(cat "$tmp_dir/update-extra.err")"

assert_contains \
  "$update_extra_error" \
  "terrapod: update accepts no arguments" \
  "Terrapod update explains rejected extra arguments"

if [ -e "$CHEZMOI_INVOKED_FILE" ]; then
  fail "Terrapod update rejects extra arguments before calling chezmoi"
fi

pass "Terrapod update rejects extra arguments before calling chezmoi"

if [ -e "$BROAD_UPGRADE_CALL_FILE" ]; then
  printf '%s\n' "unexpected broad upgrade command calls after rejected extra arguments:" >&2
  sed 's/^/  /' "$BROAD_UPGRADE_CALL_FILE" >&2
  fail "Terrapod update rejects extra arguments before broad upgrade flows"
fi

pass "Terrapod update rejects extra arguments before broad upgrade flows"

update_sibling_bin="$tmp_dir/update-sibling-bin"
mkdir -p "$update_sibling_bin"
cp "$terrapod" "$update_sibling_bin/terrapod"
chmod +x "$update_sibling_bin/terrapod"
stage_terrapod_config_reader "$update_sibling_bin"
update_sibling_handoff_file="$tmp_dir/update-sibling-handoff.args"
write_stub "$update_sibling_bin/tpod" \
  'printf "%s\n" "$*" >"'"$update_sibling_handoff_file"'"' \
  'exit 0'

: >"$update_handoff_file"
rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if ! HOME="$update_home" XDG_CONFIG_HOME="$update_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$update_sibling_bin/terrapod" update >"$tmp_dir/update-sibling.out" 2>"$tmp_dir/update-sibling.err"; then
  printf '%s\n' "sibling update stdout:" >&2
  sed 's/^/  /' "$tmp_dir/update-sibling.out" >&2
  printf '%s\n' "sibling update stderr:" >&2
  sed 's/^/  /' "$tmp_dir/update-sibling.err" >&2
  fail "Terrapod update runs successfully from a non-default install location"
fi

assert_line "$(cat "$update_sibling_handoff_file")" "apply" "Terrapod update hands off to the tpod beside the running command"

if [ -s "$update_handoff_file" ]; then
  fail "Terrapod update does not hand off to the default install location when a sibling tpod exists"
fi

pass "Terrapod update does not hand off to the default install location when a sibling tpod exists"

update_missing_home="$tmp_dir/update-missing-home"
update_missing_xdg="$tmp_dir/update-missing-xdg"
update_missing_config="$update_missing_xdg/chezmoi/chezmoi.toml"
mkdir -p "$update_missing_home" "$(dirname "$update_missing_config")"
cp "$update_config" "$update_missing_config"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if HOME="$update_missing_home" XDG_CONFIG_HOME="$update_missing_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update-missing.out" 2>"$tmp_dir/update-missing.err"; then
  fail "Terrapod update fails when no refreshed tpod command exists"
fi

pass "Terrapod update fails when no refreshed tpod command exists"

update_missing_error="$(cat "$tmp_dir/update-missing.err")"

assert_contains \
  "$update_missing_error" \
  "refreshed tpod command is missing: $(dirname "$terrapod")/tpod or $update_missing_home/.local/bin/tpod" \
  "Terrapod update names both places it looked for the refreshed tpod command"

update_fail_home="$tmp_dir/update-fail-home"
update_fail_xdg="$tmp_dir/update-fail-xdg"
update_fail_config="$update_fail_xdg/chezmoi/chezmoi.toml"
mkdir -p "$update_fail_home/.local/bin" "$(dirname "$update_fail_config")"
cp "$update_config" "$update_fail_config"
update_fail_handoff_file="$tmp_dir/update-fail-handoff.args"
write_stub "$update_fail_home/.local/bin/tpod" \
  'printf "%s\n" "$*" >"'"$update_fail_handoff_file"'"' \
  'exit 0'

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

write_stub "$tmp_dir/bin/chezmoi" \
  'printf "%s\n" invoked >"$CHEZMOI_INVOKED_FILE"' \
  'printf "%s\n" "chezmoi: source state update failed" >&2' \
  'exit 1'

if HOME="$update_fail_home" XDG_CONFIG_HOME="$update_fail_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" update >"$tmp_dir/update-failed.out" 2>"$tmp_dir/update-failed.err"; then
  fail "Terrapod update fails when chezmoi update fails"
fi

pass "Terrapod update fails when chezmoi update fails"

update_failed_error="$(cat "$tmp_dir/update-failed.err")"

assert_contains \
  "$update_failed_error" \
  "chezmoi: source state update failed" \
  "Terrapod update keeps the chezmoi error visible"

assert_contains \
  "$update_failed_error" \
  "terrapod: chezmoi update failed; fix the error above, then rerun 'tpod update'." \
  "Terrapod update guides recovery after a failed source update"

if [ -e "$update_fail_handoff_file" ]; then
  fail "Terrapod update does not hand off to apply after a failed source update"
fi

pass "Terrapod update does not hand off to apply after a failed source update"

write_stub "$tmp_dir/bin/chezmoi" \
  'printf "%s\n" invoked >"$CHEZMOI_INVOKED_FILE"' \
  ': >"$CHEZMOI_CALL_FILE"' \
  'for arg do' \
  '  printf "%s\n" "$arg" >>"$CHEZMOI_CALL_FILE"' \
  'done' \
  'exit 0'

export CHEZMOI_CALL_FILE="$tmp_dir/chezmoi-diff.args"
export CHEZMOI_INVOKED_FILE="$tmp_dir/chezmoi-diff.invoked"

write_stub "$tmp_dir/bin/chezmoi" \
  'printf "%s\n" invoked >"$CHEZMOI_INVOKED_FILE"' \
  ': >"$CHEZMOI_CALL_FILE"' \
  'for arg do' \
  '  printf "%s\n" "$arg" >>"$CHEZMOI_CALL_FILE"' \
  'done' \
  'printf "%s\n" "stub diff output"' \
  'exit 0'

write_stub "$tmp_dir/bin/uname" \
  'printf "%s\n" "Darwin"'

diff_home="$tmp_dir/diff-home"
diff_xdg="$tmp_dir/diff-xdg"
diff_config="$diff_xdg/chezmoi/chezmoi.toml"
mkdir -p "$diff_home" "$(dirname "$diff_config")"

render_complete_config macos-terminal \
  enableDevelopmentWorkspace=true enableMacosAppGroupTerminalApps=true \
  enableMacosAppGroupLauncher=true enableMacosAppGroupDevelopmentApps=true \
  enableMacosAppGroupMobileDev=true enableMacosAppGroupBrowsers=true \
  enableMacosAppGroupAiApps=true >"$diff_config"

if ! HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" diff >"$tmp_dir/diff.out" 2>"$tmp_dir/diff.err"; then
  printf '%s\n' "diff stdout:" >&2
  sed 's/^/  /' "$tmp_dir/diff.out" >&2
  printf '%s\n' "diff stderr:" >&2
  sed 's/^/  /' "$tmp_dir/diff.err" >&2
  fail "Terrapod diff runs successfully"
fi

diff_output="$(cat "$tmp_dir/diff.out")"

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "Terrapod diff delegates declared-state diff behavior to chezmoi diff" \
  diff

assert_contains \
  "$diff_output" \
  "Terrapod diff" \
  "Terrapod diff prints command context"

assert_contains \
  "$diff_output" \
  "Profile: macOS Terminal Profile" \
  "Terrapod diff prints active profile context"

assert_contains \
  "$diff_output" \
  "Config: $diff_config (present)" \
  "Terrapod diff prints config context"

assert_contains \
  "$diff_output" \
  "Optional stacks:" \
  "Terrapod diff prints optional stack section header"

assert_contains \
  "$diff_output" \
  "Optional Editor Stack         : enabled" \
  "Terrapod diff prints effective enabled Optional Editor Stack state"

assert_contains \
  "$diff_output" \
  "Optional AI Tool Stack        : enabled" \
  "Terrapod diff prints effective enabled Optional AI Tool Stack state"

assert_contains \
  "$diff_output" \
  "Optional Development Workspace: enabled" \
  "Terrapod diff prints enabled Optional Development Workspace state"

assert_contains \
  "$diff_output" \
  "macOS App Groups:" \
  "Terrapod diff prints macOS App Groups section header"

assert_contains \
  "$diff_output" \
  "terminal-apps                 : enabled" \
  "Terrapod diff prints enabled terminal-apps macOS App Group state"

assert_contains \
  "$diff_output" \
  "automation                    : disabled" \
  "Terrapod diff prints disabled automation macOS App Group state"

assert_contains \
  "$diff_output" \
  "launcher                      : enabled" \
  "Terrapod diff prints enabled launcher macOS App Group state"

assert_contains \
  "$diff_output" \
  "monitoring                    : disabled" \
  "Terrapod diff prints disabled monitoring macOS App Group state"

assert_contains \
  "$diff_output" \
  "development-apps              : enabled" \
  "Terrapod diff prints enabled development-apps macOS App Group state"

expected_macos_app_group_labels="terminal-apps
automation
launcher
monitoring
development-apps
mobile-dev
browsers
ai-apps"

status_macos_app_group_labels="$(macos_app_group_labels "$macos_status_output")"
diff_macos_app_group_labels="$(macos_app_group_labels "$diff_output")"

if [ "$status_macos_app_group_labels" != "$expected_macos_app_group_labels" ]; then
  printf '%s\n' "Terrapod status macOS App Group labels:" >&2
  printf '%s\n' "$status_macos_app_group_labels" | sed 's/^/  /' >&2
  fail "Terrapod status reports every macOS App Group in table order"
fi
pass "Terrapod status reports every macOS App Group in table order"

if [ "$diff_macos_app_group_labels" != "$status_macos_app_group_labels" ]; then
  printf '%s\n' "Terrapod diff macOS App Group labels:" >&2
  printf '%s\n' "$diff_macos_app_group_labels" | sed 's/^/  /' >&2
  printf '%s\n' "Terrapod status macOS App Group labels:" >&2
  printf '%s\n' "$status_macos_app_group_labels" | sed 's/^/  /' >&2
  fail "Terrapod diff reports the same macOS App Groups as status"
fi
pass "Terrapod diff reports the same macOS App Groups as status"

assert_contains \
  "$diff_output" \
  "Delegating declared-state diff to: chezmoi diff" \
  "Terrapod diff explains the delegated command"

assert_contains \
  "$diff_output" \
  "stub diff output" \
  "Terrapod diff includes delegated chezmoi diff output"

assert_no_ansi_escape "$diff_output" "captured Terrapod diff is plain without ANSI escapes"
assert_no_routine_emoji "$diff_output" "captured Terrapod diff has no routine emoji"

tty_diff_output="$(
  run_command_in_pty xterm unset env HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" sh "$terrapod" diff
)"
assert_has_ansi_escape "$tty_diff_output" "TTY Terrapod diff uses ANSI visual treatment"

if [ -e "$BROAD_UPGRADE_CALL_FILE" ]; then
  printf '%s\n' "unexpected broad upgrade command calls during diff:" >&2
  sed 's/^/  /' "$BROAD_UPGRADE_CALL_FILE" >&2
  fail "Terrapod diff does not call brew, apt, sudo, mise, or npm upgrade flows"
fi

pass "Terrapod diff does not call brew, apt, sudo, mise, or npm upgrade flows"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" TERRAPOD_CHEZMOI_CONFIG="$diff_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" diff --verbose >"$tmp_dir/diff-extra.out" 2>"$tmp_dir/diff-extra.err"; then
  fail "Terrapod diff rejects extra arguments"
fi

diff_extra_error="$(cat "$tmp_dir/diff-extra.err")"

assert_contains \
  "$diff_extra_error" \
  "terrapod: diff accepts no arguments" \
  "Terrapod diff explains rejected extra arguments"

if [ -e "$CHEZMOI_INVOKED_FILE" ]; then
  fail "Terrapod diff rejects extra arguments before calling chezmoi"
fi

pass "Terrapod diff rejects extra arguments before calling chezmoi"

rm -f "$CHEZMOI_CALL_FILE" "$CHEZMOI_INVOKED_FILE"

if ! HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" TERRAPOD_CHEZMOI_CONFIG="$diff_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" diff >"$tmp_dir/diff-override.out" 2>"$tmp_dir/diff-override.err"; then
  printf '%s\n' "override diff stdout:" >&2
  sed 's/^/  /' "$tmp_dir/diff-override.out" >&2
  printf '%s\n' "override diff stderr:" >&2
  sed 's/^/  /' "$tmp_dir/diff-override.err" >&2
  fail "Terrapod diff runs successfully with an explicit config override"
fi

diff_override_output="$(cat "$tmp_dir/diff-override.out")"

assert_call_args \
  "$CHEZMOI_CALL_FILE" \
  "Terrapod diff passes explicit config overrides to chezmoi diff" \
  --config "$diff_config" diff

assert_contains \
  "$diff_override_output" \
  "Delegating declared-state diff to: chezmoi --config $diff_config diff" \
  "Terrapod diff explains delegated explicit config command"

export CHEZMOI_APPLY_ARGS_FILE="$tmp_dir/chezmoi-apply.args"
export CHEZMOI_APPLY_INVOKED_FILE="$tmp_dir/chezmoi-apply.invoked"
export CHEZMOI_MANAGED_ARGS_FILE="$tmp_dir/chezmoi-managed.args"

write_stub "$tmp_dir/bin/chezmoi" \
  'command_name=' \
  'for arg do' \
  '  case "$arg" in' \
  '    apply|managed)' \
  '      command_name="$arg"' \
  '      ;;' \
  '  esac' \
  'done' \
  'case "$command_name" in' \
  '  apply)' \
  '    printf "%s\n" invoked >"$CHEZMOI_APPLY_INVOKED_FILE"' \
  '    : >"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" "stub apply output"' \
  '    exit 0' \
  '    ;;' \
  '  managed)' \
  '    : >"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" ".local/bin/terrapod"' \
  '    printf "%s\n" ".local/bin/tpod"' \
  '    if [ "${TERRAPOD_TEST_OMIT_READER:-0}" != 1 ]; then' \
  '      printf "%s\n" ".local/lib/terrapod/config-toml.sh"' \
  '    fi' \
  '    exit 0' \
  '    ;;' \
  'esac' \
  'printf "%s\n" "unexpected chezmoi command: $*" >&2' \
  'exit 91'

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"
rm -f "$BROAD_UPGRADE_CALL_FILE"

apply_incomplete_path="$(status_doctor_path apply-incomplete chezmoi git zsh mise nvim zellij apt)"
write_stub "$apply_incomplete_path/uname" 'printf "%s\n" "Linux"'
write_stub "$apply_incomplete_path/chezmoi" \
  'command_name=' \
  'for arg do' \
  '  case "$arg" in' \
  '    apply|managed)' \
  '      command_name="$arg"' \
  '      ;;' \
  '  esac' \
  'done' \
  'case "$command_name" in' \
  '  apply)' \
  '    printf "%s\n" invoked >"$CHEZMOI_APPLY_INVOKED_FILE"' \
  '    exit 0' \
  '    ;;' \
  '  managed)' \
  '    : >"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    exit 0' \
  '    ;;' \
  'esac' \
  'exit 0'

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_incomplete_vps_config" PATH="$apply_incomplete_path" \
  /bin/sh "$terrapod" apply >"$tmp_dir/apply-incomplete.out" 2>"$tmp_dir/apply-incomplete.err"; then
  fail "Terrapod apply fails before chezmoi apply when managed setup config is incomplete"
fi

apply_incomplete_error="$(cat "$tmp_dir/apply-incomplete.err")"

assert_contains "$apply_incomplete_error" "managed setup config is incomplete" "Terrapod apply explains incomplete managed setup config"
assert_contains "$apply_incomplete_error" "enableMacosAppGroupDevelopmentApps" "Terrapod apply reports missing managed setup keys even on VPS"
assert_contains "$apply_incomplete_error" "Run 'tpod setup' or 'tpod configure <minimal|development>' to complete the managed setup config." "Terrapod apply guides incomplete config recovery with tpod setup or configure"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects incomplete config before calling chezmoi apply"
fi

if [ -e "$CHEZMOI_MANAGED_ARGS_FILE" ]; then
  fail "Terrapod apply rejects incomplete config before post-apply validation"
fi

apply_missing_home="$tmp_dir/apply-missing-home"
apply_missing_xdg="$tmp_dir/apply-missing-xdg"
apply_missing_config="$apply_missing_xdg/chezmoi/chezmoi.toml"
mkdir -p "$apply_missing_home" "$apply_missing_xdg"
rm -f "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if HOME="$apply_missing_home" XDG_CONFIG_HOME="$apply_missing_xdg" PATH="$apply_incomplete_path" \
  /bin/sh "$terrapod" apply >"$tmp_dir/apply-missing.out" 2>"$tmp_dir/apply-missing.err"; then
  fail "Terrapod apply fails when the managed setup config is missing"
fi

apply_missing_output="$(cat "$tmp_dir/apply-missing.out")"
apply_missing_error="$(cat "$tmp_dir/apply-missing.err")"

assert_contains "$apply_missing_output" "Config:" "Terrapod apply prints a Config section for missing managed setup config"
assert_contains "$apply_missing_output" "(missing; incomplete managed setup config)" "Terrapod apply reports missing managed setup config in the Config section"
assert_contains "$apply_missing_output" "Preflight: config file is missing" "Terrapod apply reports a missing config file before completeness guidance"
assert_not_contains "$apply_missing_output" "chezmoi defaults apply" "Terrapod apply does not say chezmoi defaults apply for missing config"
assert_not_contains "$apply_missing_output" "chezmoi defaults will apply" "Terrapod apply does not say chezmoi defaults will apply for missing config"
assert_contains "$apply_missing_error" "managed setup config is incomplete" "Terrapod apply explains missing managed setup config"
assert_contains "$apply_missing_error" "Run 'tpod setup' or 'tpod configure <minimal|development>' to complete the managed setup config." "Terrapod apply guides missing config recovery with tpod setup or configure"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects missing config before calling chezmoi apply"
fi

if [ -e "$CHEZMOI_MANAGED_ARGS_FILE" ]; then
  fail "Terrapod apply rejects missing config before post-apply validation"
fi

apply_inline_config="$tmp_dir/apply-inline-table.toml"
render_complete_config vps-shell | awk '
    NR == 1 { printf "data = { "; next }
    NR > 2 { printf ", " }
    { printf "%s", $0 }
    END { print " }" }
  ' >"$apply_inline_config"
rm -f "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$apply_inline_config" PATH="$apply_incomplete_path" \
  /bin/sh "$terrapod" apply >"$tmp_dir/apply-inline-table.out" 2>"$tmp_dir/apply-inline-table.err"; then
  fail "Terrapod apply rejects inline data table config before chezmoi apply"
fi

apply_inline_error="$(cat "$tmp_dir/apply-inline-table.err")"

assert_contains "$apply_inline_error" "unsupported inline data table" "Terrapod apply reports unsupported inline data table config"
assert_not_contains "$apply_inline_error" "managed setup config is incomplete" "Terrapod apply does not misreport inline data table config as missing managed setup keys"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects inline data table config before calling chezmoi apply"
fi

if [ -e "$CHEZMOI_MANAGED_ARGS_FILE" ]; then
  fail "Terrapod apply rejects inline data table config before post-apply validation"
fi

rm -f "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_unsafe_multiline_config" PATH="$apply_incomplete_path" \
  /bin/sh "$terrapod" apply >"$tmp_dir/apply-unsafe-multiline.out" 2>"$tmp_dir/apply-unsafe-multiline.err"; then
  fail "Terrapod apply rejects unsupported multiline config before chezmoi apply"
fi

apply_unsafe_multiline_output="$(cat "$tmp_dir/apply-unsafe-multiline.out")"
apply_unsafe_multiline_error="$(cat "$tmp_dir/apply-unsafe-multiline.err")"

assert_contains "$apply_unsafe_multiline_output" "Config: $status_unsafe_multiline_config (unsupported managed setup config)" "Terrapod apply reports unsupported multiline config in the Config section"
assert_contains "$apply_unsafe_multiline_error" "unsupported multiline string" "Terrapod apply reports unsupported multiline config"
assert_not_contains "$apply_unsafe_multiline_error" "managed setup config is incomplete" "Terrapod apply does not misreport unsupported multiline config as missing managed setup keys"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects unsupported multiline config before calling chezmoi apply"
fi

if [ -e "$CHEZMOI_MANAGED_ARGS_FILE" ]; then
  fail "Terrapod apply rejects unsupported multiline config before post-apply validation"
fi

rm -f "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if TERRAPOD_OS_RELEASE_FILE="$status_ubuntu_os_release" TERRAPOD_CHEZMOI_CONFIG="$status_quoted_value_config" PATH="$apply_incomplete_path" \
  /bin/sh "$terrapod" apply >"$tmp_dir/apply-quoted-value.out" 2>"$tmp_dir/apply-quoted-value.err"; then
  fail "Terrapod apply rejects a quoted Managed Setting value before chezmoi apply"
fi

apply_quoted_value_output="$(cat "$tmp_dir/apply-quoted-value.out")"
apply_quoted_value_error="$(cat "$tmp_dir/apply-quoted-value.err")"

assert_contains "$apply_quoted_value_output" "Config: $status_quoted_value_config (unsupported managed setup config)" "Terrapod apply reports a quoted Managed Setting value in the Config section"
assert_contains "$apply_quoted_value_error" "unsupported Managed Setting value for enableEditorStack in config; rewrite it as bare true or false" "Terrapod apply names the quoted Managed Setting and says to rewrite it as a bare boolean"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects a quoted Managed Setting value before calling chezmoi apply"
fi

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"
rm -f "$BROAD_UPGRADE_CALL_FILE"

apply_marker_state="$tmp_dir/apply-marker-state"
HOME="$tmp_dir/apply-marker-home" XDG_STATE_HOME="$apply_marker_state" sh -c \
  '. "$1"; terrapod_install_warning_write mise-tools "mise tool install needs attention" "Run tpod apply after fixing mise tool installation output."' \
  sh "$install_warnings_lib"

apply_marker_dir="$apply_marker_state/terrapod/install-warnings"
mkdir -p "$apply_marker_dir"
printf '%s\n' "category='managed-package-migration'" >"$apply_marker_dir/managed-package-migration"
printf '%s\n' "category='optional-ai-cli-tools'" >"$apply_marker_dir/ai-cli-tools"

if ! HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" XDG_STATE_HOME="$apply_marker_state" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply.out" 2>"$tmp_dir/apply.err"; then
  printf '%s\n' "apply stdout:" >&2
  sed 's/^/  /' "$tmp_dir/apply.out" >&2
  printf '%s\n' "apply stderr:" >&2
  sed 's/^/  /' "$tmp_dir/apply.err" >&2
  fail "Terrapod apply runs successfully"
fi

apply_output="$(cat "$tmp_dir/apply.out")"

assert_line \
  "$apply_output" \
  "Removed retired install warning marker: managed-package-migration" \
  "Terrapod apply reports each retired install warning marker it removed"

if [ -e "$apply_marker_dir/managed-package-migration" ]; then
  fail "Terrapod apply removes retired install warning marker files"
fi
pass "Terrapod apply removes retired install warning marker files"

if [ ! -f "$apply_marker_dir/mise-tools" ]; then
  fail "Terrapod apply keeps current install warning marker files"
fi
pass "Terrapod apply keeps current install warning marker files"

if [ ! -f "$apply_marker_dir/ai-cli-tools" ]; then
  fail "Terrapod apply keeps legacy alias install warning marker files"
fi
pass "Terrapod apply keeps legacy alias install warning marker files"

assert_call_args \
  "$CHEZMOI_APPLY_ARGS_FILE" \
  "Terrapod apply delegates declared-state apply behavior to chezmoi apply" \
  apply

assert_call_args \
  "$CHEZMOI_MANAGED_ARGS_FILE" \
  "Terrapod apply validates managed targets with chezmoi managed" \
  managed

assert_contains \
  "$apply_output" \
  "Terrapod apply" \
  "Terrapod apply prints command context"

assert_contains \
  "$apply_output" \
  "Profile: macOS Terminal Profile" \
  "Terrapod apply prints active profile context"

assert_contains \
  "$apply_output" \
  "Config: $diff_config (present)" \
  "Terrapod apply prints config context"

assert_contains \
  "$apply_output" \
  "Optional stacks:" \
  "Terrapod apply prints optional stack section header"

assert_contains \
  "$apply_output" \
  "Optional Editor Stack         : enabled" \
  "Terrapod apply prints effective enabled Optional Editor Stack state"

assert_contains \
  "$apply_output" \
  "Optional AI Tool Stack        : enabled" \
  "Terrapod apply prints effective enabled Optional AI Tool Stack state"

assert_contains \
  "$apply_output" \
  "Optional Development Workspace: enabled" \
  "Terrapod apply prints enabled Optional Development Workspace state"

assert_contains \
  "$apply_output" \
  "terminal-apps                 : enabled" \
  "Terrapod apply prints enabled terminal-apps macOS App Group state"

assert_contains \
  "$apply_output" \
  "automation                    : disabled" \
  "Terrapod apply prints disabled automation macOS App Group state"

assert_contains \
  "$apply_output" \
  "launcher                      : enabled" \
  "Terrapod apply prints enabled launcher macOS App Group state"

assert_contains \
  "$apply_output" \
  "monitoring                    : disabled" \
  "Terrapod apply prints disabled monitoring macOS App Group state"

assert_contains \
  "$apply_output" \
  "development-apps              : enabled" \
  "Terrapod apply prints enabled development-apps macOS App Group state"

assert_contains \
  "$apply_output" \
  "Preflight: chezmoi is available" \
  "Terrapod apply confirms chezmoi preflight"

assert_contains \
  "$apply_output" \
  "Preflight: config file is readable" \
  "Terrapod apply confirms readable config preflight"

assert_contains \
  "$apply_output" \
  "Delegating declared-state apply to: chezmoi apply" \
  "Terrapod apply explains the delegated command"

assert_contains \
  "$apply_output" \
  "stub apply output" \
  "Terrapod apply includes delegated chezmoi apply output"

assert_contains \
  "$apply_output" \
  "Post-apply validation: Terrapod command is managed" \
  "Terrapod apply validates the Terrapod command managed target"

assert_contains \
  "$apply_output" \
  "Post-apply validation: tpod alias is managed" \
  "Terrapod apply validates the tpod alias managed target"

assert_contains \
  "$apply_output" \
  "Remaining install warnings:" \
  "Terrapod apply surfaces remaining install warning markers after apply"

assert_contains \
  "$apply_output" \
  "mise-tools: mise tool install needs attention" \
  "Terrapod apply prints remaining install warning marker summaries without failing solely because markers remain"

assert_no_ansi_escape "$apply_output" "captured Terrapod apply is plain without ANSI escapes"
assert_no_routine_emoji "$apply_output" "captured Terrapod apply has no routine emoji"

cp "$tmp_dir/bin/chezmoi" "$tmp_dir/chezmoi-before-observation"
write_stub "$tmp_dir/bin/chezmoi" \
  'for arg do' \
  '  case "$arg" in' \
  '    apply)' \
  '      . "$TERRAPOD_TEST_WARNING_LIB"' \
  '      terrapod_install_warning_clear ubuntu-bootstrap' \
  '      terrapod_install_warning_write homebrew-core "post-apply summary" "post-apply guidance"' \
  '      terrapod_install_warning_write mise-tools "new marker summary" "new marker guidance"' \
  '      exit "$TERRAPOD_TEST_APPLY_EXIT"' \
  '      ;;' \
  '    managed)' \
  '      printf "%s\n" .local/bin/terrapod .local/bin/tpod .local/lib/terrapod/config-toml.sh' \
  '      exit 0' \
  '      ;;' \
  '  esac' \
  'done' \
  'exit 92'

for apply_exit in 0 91; do
  for read_mode in fail delete replace read; do
    observation_state="$tmp_dir/apply-observation-$apply_exit-$read_mode"
    XDG_STATE_HOME="$observation_state" sh -c \
      '. "$1"; terrapod_install_warning_write homebrew-core "pre-apply summary" "pre-apply guidance"; terrapod_install_warning_write ubuntu-bootstrap "cleared summary" "cleared guidance"' \
      sh "$install_warnings_lib"
    observation_status=0
    observation_output="$(
      HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" XDG_STATE_HOME="$observation_state" \
        TERRAPOD_TEST_WARNING_LIB="$install_warnings_lib" TERRAPOD_TEST_WARNING_READ_MODE="$read_mode" \
        TERRAPOD_INSTALL_WARNINGS_LIB="$warning_reader_fixture" TERRAPOD_TEST_APPLY_EXIT="$apply_exit" \
        PATH="$tmp_dir/bin:/usr/bin:/bin" sh "$terrapod" apply 2>&1
    )" || observation_status=$?
    expected_status=0
    [ "$apply_exit" = 0 ] || expected_status=1
    assert_status "$observation_status" "$expected_status" "apply preserves exit policy for apply=$apply_exit and read=$read_mode"
    assert_contains "$observation_output" "Remaining install warnings:" "apply reports fresh observations for apply=$apply_exit and read=$read_mode"
    assert_not_contains "$observation_output" "pre-apply summary" "apply discards pre-apply observations for apply=$apply_exit and read=$read_mode"
    assert_not_contains "$observation_output" "ubuntu-bootstrap:" "apply does not display a marker cleared during apply=$apply_exit and read=$read_mode"
    case "$read_mode" in
      fail|delete)
        assert_contains "$observation_output" "homebrew-core: unknown" "apply retains an unreadable replaced marker for apply=$apply_exit and read=$read_mode"
        assert_contains "$observation_output" "mise-tools: unknown" "apply retains an unreadable new marker for apply=$apply_exit and read=$read_mode"
        assert_contains "$observation_output" "Guidance: unknown" "apply reports unknown guidance for apply=$apply_exit and read=$read_mode"
        ;;
      *)
        assert_contains "$observation_output" "homebrew-core: post-apply summary" "apply captures a marker replaced during apply=$apply_exit and read=$read_mode"
        assert_contains "$observation_output" "Guidance: post-apply guidance" "apply renders guidance from the captured version for apply=$apply_exit and read=$read_mode"
        assert_contains "$observation_output" "mise-tools: new marker summary" "apply captures a marker written during apply=$apply_exit and read=$read_mode"
        assert_not_contains "$observation_output" "replacement guidance" "apply never rereads captured fields for apply=$apply_exit and read=$read_mode"
        ;;
    esac
    if [ "$read_mode" = replace ]; then
      current_summary="$(XDG_STATE_HOME="$observation_state" sh -c \
        '. "$1"; terrapod_install_warning_value homebrew-core summary' sh "$install_warnings_lib")"
      assert_equals "$current_summary" "replacement summary" "post-apply observation interleaves atomic replacement after apply=$apply_exit"
    fi
  done
done
cp "$tmp_dir/chezmoi-before-observation" "$tmp_dir/bin/chezmoi"

tty_apply_output="$(
  run_command_in_pty xterm unset env HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" sh "$terrapod" apply
)"
assert_has_ansi_escape "$tty_apply_output" "TTY Terrapod apply uses ANSI visual treatment"

if [ -e "$BROAD_UPGRADE_CALL_FILE" ]; then
  printf '%s\n' "unexpected broad upgrade command calls during apply:" >&2
  sed 's/^/  /' "$BROAD_UPGRADE_CALL_FILE" >&2
  fail "Terrapod apply does not call brew, apt, sudo, mise, or npm upgrade flows"
fi

pass "Terrapod apply does not call brew, apt, sudo, mise, or npm upgrade flows"

real_chezmoi="$(PATH="$system_path" command -v chezmoi 2>/dev/null || true)"
if [ -z "$real_chezmoi" ]; then
  fail "desktop apply recalculation test requires chezmoi"
fi

# run_before_10-reconcile-homebrew.sh.tmpl gates its whole macOS App Group
# section on `eq .chezmoi.os "darwin"`, so on any other OS the rendered script
# never runs a desktop app bundle and no homebrew-desktop-apps marker can
# exist. The scenario is unreachable rather than failing.
if [ "$host_os" = "Darwin" ]; then
  desktop_apply_source="$tmp_dir/desktop-apply-source"
  desktop_apply_home="$tmp_dir/desktop-apply-home"
  desktop_apply_state="$tmp_dir/desktop-apply-state"
  desktop_apply_bin="$tmp_dir/desktop-apply-prefix/bin"
  desktop_apply_log="$tmp_dir/desktop-apply-brew.log"
  desktop_apply_config="$tmp_dir/desktop-apply.toml"
  mkdir -p "$desktop_apply_home" "$desktop_apply_bin"
  copy_desktop_apply_source_fixture "$desktop_apply_source" "$desktop_apply_bin/brew"
  ln -s "$real_chezmoi" "$desktop_apply_bin/chezmoi"
  write_brew_bundle_stub "$desktop_apply_bin/brew"

  write_desktop_apply_config "$desktop_apply_config" "$desktop_apply_source" "$desktop_apply_home" true true

  if ! HOME="$desktop_apply_home" XDG_STATE_HOME="$desktop_apply_state" TERRAPOD_CHEZMOI_CONFIG="$desktop_apply_config" MACOS_BREW_LOG="$desktop_apply_log" MACOS_BREW_FAIL_CASKS="ghostty raycast" PATH="$desktop_apply_bin:/usr/bin:/bin" \
    /bin/sh "$terrapod" apply >"$tmp_dir/desktop-apply-first.out" 2>"$tmp_dir/desktop-apply-first.err"; then
    printf '%s\n' "desktop apply first stdout:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-first.out" >&2
    printf '%s\n' "desktop apply first stderr:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-first.err" >&2
    fail "Terrapod apply succeeds when desktop App Group casks fail with a marker"
  fi

  desktop_apply_marker="$desktop_apply_state/terrapod/install-warnings/homebrew-desktop-apps"
  desktop_apply_marker_text="$(cat "$desktop_apply_marker")"
  assert_contains "$desktop_apply_marker_text" "failed casks: ghostty, raycast" "Terrapod apply records failed casks from enabled terminal and launcher groups"
  assert_contains "$desktop_apply_marker_text" "App Groups: terminal-apps, launcher" "Terrapod apply records failed App Groups from enabled terminal and launcher groups"

  if ! HOME="$desktop_apply_home" XDG_STATE_HOME="$desktop_apply_state" TERRAPOD_CHEZMOI_CONFIG="$desktop_apply_config" MACOS_BREW_LOG="$desktop_apply_log" PATH="$desktop_apply_bin:/usr/bin:/bin" \
    /bin/sh "$terrapod" apply >"$tmp_dir/desktop-apply-retry-success.out" 2>"$tmp_dir/desktop-apply-retry-success.err"; then
    printf '%s\n' "desktop apply retry success stdout:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-retry-success.out" >&2
    printf '%s\n' "desktop apply retry success stderr:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-retry-success.err" >&2
    fail "Terrapod apply retries desktop App Group failures with unchanged settings"
  fi

  if [ -e "$desktop_apply_marker" ]; then
    fail "Terrapod apply clears a desktop App Group marker after unchanged-settings retry succeeds"
  fi
  pass "Terrapod apply clears a desktop App Group marker after unchanged-settings retry succeeds"

  if ! HOME="$desktop_apply_home" XDG_STATE_HOME="$desktop_apply_state" TERRAPOD_CHEZMOI_CONFIG="$desktop_apply_config" MACOS_BREW_LOG="$desktop_apply_log" MACOS_BREW_FAIL_CASKS="ghostty raycast" PATH="$desktop_apply_bin:/usr/bin:/bin" \
    /bin/sh "$terrapod" apply >"$tmp_dir/desktop-apply-recreate.out" 2>"$tmp_dir/desktop-apply-recreate.err"; then
    printf '%s\n' "desktop apply recreate stdout:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-recreate.out" >&2
    printf '%s\n' "desktop apply recreate stderr:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-recreate.err" >&2
    fail "Terrapod apply recreates desktop App Group marker before disabled-group recalculation"
  fi

  write_desktop_apply_config "$desktop_apply_config" "$desktop_apply_source" "$desktop_apply_home" true false

  if ! HOME="$desktop_apply_home" XDG_STATE_HOME="$desktop_apply_state" TERRAPOD_CHEZMOI_CONFIG="$desktop_apply_config" MACOS_BREW_LOG="$desktop_apply_log" MACOS_BREW_FAIL_CASKS="ghostty raycast" PATH="$desktop_apply_bin:/usr/bin:/bin" \
    /bin/sh "$terrapod" apply >"$tmp_dir/desktop-apply-terminal-only.out" 2>"$tmp_dir/desktop-apply-terminal-only.err"; then
    printf '%s\n' "desktop apply terminal-only stdout:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-terminal-only.out" >&2
    printf '%s\n' "desktop apply terminal-only stderr:" >&2
    sed 's/^/  /' "$tmp_dir/desktop-apply-terminal-only.err" >&2
    fail "Terrapod apply succeeds when disabled launcher failures are recalculated away"
  fi

  desktop_apply_marker_text="$(cat "$desktop_apply_marker")"
  assert_contains "$desktop_apply_marker_text" "failed casks: ghostty" "Terrapod apply retains enabled terminal-apps failure after App Group settings change"
  assert_contains "$desktop_apply_marker_text" "App Groups: terminal-apps" "Terrapod apply retains enabled terminal-apps group after App Group settings change"
  assert_not_contains "$desktop_apply_marker_text" "raycast" "Terrapod apply removes disabled launcher cask from marker content"
  assert_not_contains "$desktop_apply_marker_text" "launcher" "Terrapod apply removes disabled launcher group from marker content"
else
  skip "Terrapod apply desktop App Group marker recalculation (requires macOS)"
fi

core_apply_source="$tmp_dir/core-apply-source"
core_apply_home="$tmp_dir/core-apply-home"
core_apply_state="$tmp_dir/core-apply-state"
core_apply_bin="$tmp_dir/core-apply-prefix/bin"
core_apply_log="$tmp_dir/core-apply-brew.log"
core_apply_config="$tmp_dir/core-apply.toml"
core_apply_prefix="$tmp_dir/core-apply-prefix"
core_apply_installed="$tmp_dir/core-apply-installed"
mkdir -p "$core_apply_home" "$core_apply_bin" "$core_apply_prefix"
chmod 555 "$core_apply_prefix"
copy_desktop_apply_source_fixture "$core_apply_source" "$core_apply_bin/brew"
ln -s "$real_chezmoi" "$core_apply_bin/chezmoi"
write_brew_bundle_stub "$core_apply_bin/brew"
write_desktop_apply_config "$core_apply_config" "$core_apply_source" "$core_apply_home" false false

if ! HOME="$core_apply_home" XDG_STATE_HOME="$core_apply_state" TERRAPOD_CHEZMOI_CONFIG="$core_apply_config" MACOS_BREW_LOG="$core_apply_log" MACOS_BREW_PREFIX="$core_apply_prefix" MACOS_BREW_FAIL_FORMULAE="gum" PATH="$core_apply_bin:/usr/bin:/bin" \
  /bin/sh "$terrapod" apply >"$tmp_dir/core-apply-first.out" 2>"$tmp_dir/core-apply-first.err"; then
  printf '%s\n' "core apply first stdout:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-first.out" >&2
  printf '%s\n' "core apply first stderr:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-first.err" >&2
  fail "Terrapod apply succeeds when core Homebrew bundle fails with a marker"
fi
chmod 755 "$core_apply_prefix"

core_apply_marker="$core_apply_state/terrapod/install-warnings/homebrew-core"
core_apply_marker_text="$(cat "$core_apply_marker")"
assert_contains "$core_apply_marker_text" "failed formulae: gum" "Terrapod apply records failed core formula detail"
assert_contains "$core_apply_marker_text" "Homebrew prefix is not writable: $core_apply_prefix" "Terrapod apply records shared-prefix permission guidance"
assert_not_contains "$core_apply_marker_text" "chown" "Terrapod apply core guidance avoids broad ownership command guidance"

if ! HOME="$core_apply_home" XDG_STATE_HOME="$core_apply_state" TERRAPOD_CHEZMOI_CONFIG="$core_apply_config" MACOS_BREW_LOG="$core_apply_log" MACOS_BREW_INSTALLED_FILE="$core_apply_installed" PATH="$core_apply_bin:/usr/bin:/bin" \
  /bin/sh "$terrapod" apply >"$tmp_dir/core-apply-retry-success.out" 2>"$tmp_dir/core-apply-retry-success.err"; then
  printf '%s\n' "core apply retry success stdout:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-retry-success.out" >&2
  printf '%s\n' "core apply retry success stderr:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-retry-success.err" >&2
  fail "Terrapod apply retries core Homebrew marker and succeeds"
fi

if [ -e "$core_apply_marker" ]; then
  fail "Terrapod apply clears a core Homebrew marker after retry succeeds"
fi
pass "Terrapod apply clears a core Homebrew marker after retry succeeds"

rm -f "$core_apply_installed"
if ! HOME="$core_apply_home" XDG_STATE_HOME="$core_apply_state" TERRAPOD_CHEZMOI_CONFIG="$core_apply_config" MACOS_BREW_LOG="$core_apply_log" MACOS_BREW_INSTALLED_FILE="$core_apply_installed" PATH="$core_apply_bin:/usr/bin:/bin" \
  /bin/sh "$terrapod" apply >"$tmp_dir/core-apply-restore-missing.out" 2>"$tmp_dir/core-apply-restore-missing.err"; then
  printf '%s\n' "core apply restore missing stdout:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-restore-missing.out" >&2
  printf '%s\n' "core apply restore missing stderr:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-restore-missing.err" >&2
  fail "Terrapod apply succeeds while restoring a manually removed core Homebrew package"
fi

if [ ! -e "$core_apply_installed" ]; then
  fail "Terrapod apply restores a manually removed core Homebrew package without a failure marker"
fi
pass "Terrapod apply restores a manually removed core Homebrew package without a failure marker"

HOME="$core_apply_home" XDG_STATE_HOME="$core_apply_state" sh -c \
  '. "$1"; terrapod_install_warning_write homebrew-core "Homebrew core install needs attention" "old apply core warning."' \
  sh "$install_warnings_lib"

if ! HOME="$core_apply_home" XDG_STATE_HOME="$core_apply_state" TERRAPOD_CHEZMOI_CONFIG="$core_apply_config" MACOS_BREW_LOG="$core_apply_log" MACOS_BREW_FAIL_FORMULAE="btop" PATH="$core_apply_bin:/usr/bin:/bin" \
  /bin/sh "$terrapod" apply >"$tmp_dir/core-apply-retry-failure.out" 2>"$tmp_dir/core-apply-retry-failure.err"; then
  printf '%s\n' "core apply retry failure stdout:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-retry-failure.out" >&2
  printf '%s\n' "core apply retry failure stderr:" >&2
  sed 's/^/  /' "$tmp_dir/core-apply-retry-failure.err" >&2
    fail "Terrapod apply replaces a core Homebrew marker after retry fails"
fi

core_apply_marker_text="$(cat "$core_apply_marker")"
assert_contains "$core_apply_marker_text" "failed formulae: btop" "Terrapod apply replaces core marker with current failed formula detail"
assert_not_contains "$core_apply_marker_text" "old apply core warning" "Terrapod apply removes stale core marker guidance after failed retry"

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply --dry-run >"$tmp_dir/apply-extra.out" 2>"$tmp_dir/apply-extra.err"; then
  fail "Terrapod apply rejects extra arguments"
fi

apply_extra_error="$(cat "$tmp_dir/apply-extra.err")"

assert_contains \
  "$apply_extra_error" \
  "terrapod: apply accepts no arguments" \
  "Terrapod apply explains rejected extra arguments"

if [ -e "$CHEZMOI_APPLY_INVOKED_FILE" ]; then
  fail "Terrapod apply rejects extra arguments before calling chezmoi apply"
fi

pass "Terrapod apply rejects extra arguments before calling chezmoi apply"

write_stub "$tmp_dir/bin/chezmoi" \
  'command_name=' \
  'for arg do' \
  '  case "$arg" in' \
  '    apply|managed)' \
  '      command_name="$arg"' \
  '      ;;' \
  '  esac' \
  'done' \
  'case "$command_name" in' \
  '  apply)' \
  '    printf "%s\n" invoked >"$CHEZMOI_APPLY_INVOKED_FILE"' \
  '    . "$TERRAPOD_APPLY_FAILURE_MARKER_LIB"' \
  '    terrapod_install_warning_write mise-tools "mise tool install needs attention" "Run tpod apply after fixing mise tool installation output."' \
  '    printf "%s\n" "simulated apply failure" >&2' \
  '    exit 91' \
  '    ;;' \
  'esac' \
  'printf "%s\n" "unexpected chezmoi command: $*" >&2' \
  'exit 92'

apply_failure_marker_state="$tmp_dir/apply-failure-marker-state"
apply_failure_marker_dir="$apply_failure_marker_state/terrapod/install-warnings"
mkdir -p "$apply_failure_marker_dir"
printf '%s\n' "category='managed-package-migration'" >"$apply_failure_marker_dir/managed-package-migration"

if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" XDG_STATE_HOME="$apply_failure_marker_state" TERRAPOD_APPLY_FAILURE_MARKER_LIB="$install_warnings_lib" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply-failure.out" 2>"$tmp_dir/apply-failure.err"; then
  fail "Terrapod apply fails when delegated chezmoi apply fails"
fi

apply_failure_output="$(cat "$tmp_dir/apply-failure.out")"
apply_failure_error="$(cat "$tmp_dir/apply-failure.err")"

if [ -e "$apply_failure_marker_dir/managed-package-migration" ]; then
  fail "Terrapod apply prunes retired install warning markers even when delegated chezmoi apply fails"
fi
pass "Terrapod apply prunes retired install warning markers even when delegated chezmoi apply fails"

assert_line \
  "$apply_failure_output" \
  "Removed retired install warning marker: managed-package-migration" \
  "Terrapod apply reports pruned markers before delegating to chezmoi apply"

assert_contains \
  "$apply_failure_error" \
  "terrapod: chezmoi apply failed; fix the error above, then rerun 'tpod apply'." \
  "Terrapod apply failure guidance uses tpod"

assert_not_contains \
  "$apply_failure_error" \
  "rerun 'terrapod apply'" \
  "Terrapod apply failure avoids old rerun command"

assert_contains \
  "$apply_failure_output" \
  "Remaining install warnings:" \
  "Terrapod apply surfaces remaining install warning markers when delegated chezmoi apply fails"

assert_contains \
  "$apply_failure_output" \
  "mise-tools: mise tool install needs attention" \
  "Terrapod apply prints marker summaries when delegated chezmoi apply fails"

write_stub "$tmp_dir/bin/chezmoi" \
  'command_name=' \
  'for arg do' \
  '  case "$arg" in' \
  '    apply|managed)' \
  '      command_name="$arg"' \
  '      ;;' \
  '  esac' \
  'done' \
  'case "$command_name" in' \
  '  apply)' \
  '    printf "%s\n" invoked >"$CHEZMOI_APPLY_INVOKED_FILE"' \
  '    : >"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" "stub apply output"' \
  '    exit 0' \
  '    ;;' \
  '  managed)' \
  '    : >"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" ".local/bin/terrapod"' \
  '    printf "%s\n" ".local/bin/tpod"' \
  '    if [ "${TERRAPOD_TEST_OMIT_READER:-0}" != 1 ]; then' \
  '      printf "%s\n" ".local/lib/terrapod/config-toml.sh"' \
  '    fi' \
  '    exit 0' \
  '    ;;' \
  'esac' \
  'printf "%s\n" "unexpected chezmoi command: $*" >&2' \
  'exit 91'

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if ! HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" TERRAPOD_CHEZMOI_CONFIG="$diff_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply-override.out" 2>"$tmp_dir/apply-override.err"; then
  printf '%s\n' "override apply stdout:" >&2
  sed 's/^/  /' "$tmp_dir/apply-override.out" >&2
  printf '%s\n' "override apply stderr:" >&2
  sed 's/^/  /' "$tmp_dir/apply-override.err" >&2
  fail "Terrapod apply runs successfully with an explicit config override"
fi

apply_override_output="$(cat "$tmp_dir/apply-override.out")"

assert_call_args \
  "$CHEZMOI_APPLY_ARGS_FILE" \
  "Terrapod apply passes explicit config overrides to chezmoi apply" \
  --config "$diff_config" apply

assert_call_args \
  "$CHEZMOI_MANAGED_ARGS_FILE" \
  "Terrapod apply passes explicit config overrides to chezmoi managed" \
  --config "$diff_config" managed

assert_contains \
  "$apply_override_output" \
  "Delegating declared-state apply to: chezmoi --config $diff_config apply" \
  "Terrapod apply explains delegated explicit config command"

symlink_config_target="$tmp_dir/symlink-target-chezmoi.toml"
symlink_config="$tmp_dir/symlink-chezmoi.toml"
cp "$diff_config" "$symlink_config_target"
ln -s "$symlink_config_target" "$symlink_config"

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if ! HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" TERRAPOD_CHEZMOI_CONFIG="$symlink_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply-symlink.out" 2>"$tmp_dir/apply-symlink.err"; then
  printf '%s\n' "symlink config apply stdout:" >&2
  sed 's/^/  /' "$tmp_dir/apply-symlink.out" >&2
  printf '%s\n' "symlink config apply stderr:" >&2
  sed 's/^/  /' "$tmp_dir/apply-symlink.err" >&2
  fail "Terrapod apply accepts a symlink to a regular config file"
fi

apply_symlink_output="$(cat "$tmp_dir/apply-symlink.out")"

assert_call_args \
  "$CHEZMOI_APPLY_ARGS_FILE" \
  "Terrapod apply delegates with a symlink config path" \
  --config "$symlink_config" apply

assert_call_args \
  "$CHEZMOI_MANAGED_ARGS_FILE" \
  "Terrapod apply validates managed targets with a symlink config path" \
  --config "$symlink_config" managed

assert_contains \
  "$apply_symlink_output" \
  "Preflight: config file is readable" \
  "Terrapod apply treats symlinked config files as readable"

# Startup already loaded the reader; post-apply inventory must still include it.
for reader_config_override in "" "$diff_config"; do
  if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" \
    TERRAPOD_CHEZMOI_CONFIG="$reader_config_override" TERRAPOD_TEST_OMIT_READER=1 \
    PATH="$tmp_dir/bin:/usr/bin:/bin" \
    sh "$terrapod" apply >"$tmp_dir/apply-reader.out" 2>"$tmp_dir/apply-reader.err"; then
    fail "Terrapod apply fails when the managed config reader is not managed"
  fi
  reader_validation_error="$(cat "$tmp_dir/apply-reader.err")"
  assert_contains "$reader_validation_error" \
    "managed config reader is not managed (.local/lib/terrapod/config-toml.sh missing)" \
    "Terrapod apply explains the missing managed config reader"
  if [ -n "$reader_config_override" ]; then
    reader_inspect_command="tpod chezmoi -- --config $reader_config_override managed"
  else
    reader_inspect_command="tpod chezmoi -- managed"
  fi
  assert_contains "$reader_validation_error" \
    "Run '$reader_inspect_command' to inspect managed targets, then rerun 'tpod apply'." \
    "missing reader guidance respects the selected config"
done

write_stub "$tmp_dir/bin/chezmoi" \
  'command_name=' \
  'for arg do' \
  '  case "$arg" in' \
  '    apply|managed)' \
  '      command_name="$arg"' \
  '      ;;' \
  '  esac' \
  'done' \
  'case "$command_name" in' \
  '  apply)' \
  '    printf "%s\n" invoked >"$CHEZMOI_APPLY_INVOKED_FILE"' \
  '    : >"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_APPLY_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" "stub apply output"' \
  '    exit 0' \
  '    ;;' \
  '  managed)' \
  '    : >"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    for arg do' \
  '      printf "%s\n" "$arg" >>"$CHEZMOI_MANAGED_ARGS_FILE"' \
  '    done' \
  '    printf "%s\n" ".local/bin/terrapod"' \
  '    exit 0' \
  '    ;;' \
  'esac' \
  'printf "%s\n" "unexpected chezmoi command: $*" >&2' \
  'exit 91'

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" XDG_STATE_HOME="$apply_marker_state" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply-validation.out" 2>"$tmp_dir/apply-validation.err"; then
  fail "Terrapod apply fails when tpod alias is not managed"
fi

apply_validation_output="$(cat "$tmp_dir/apply-validation.out")"
apply_validation_error="$(cat "$tmp_dir/apply-validation.err")"

assert_contains \
  "$apply_validation_error" \
  "terrapod: post-apply validation failed: tpod alias is not managed (.local/bin/tpod missing)" \
  "Terrapod apply explains missing tpod alias managed target"

assert_contains \
  "$apply_validation_error" \
  "Run 'tpod chezmoi -- managed' to inspect managed targets, then rerun 'tpod apply'." \
  "Terrapod apply gives actionable post-apply validation guidance with tpod"

assert_not_contains \
  "$apply_validation_error" \
  "Run 'terrapod chezmoi -- managed'" \
  "Terrapod apply avoids old post-apply validation inspection command"

assert_contains \
  "$apply_validation_output" \
  "Remaining install warnings:" \
  "Terrapod apply still surfaces install warning markers when post-apply validation fails"

rm -f "$CHEZMOI_APPLY_ARGS_FILE" "$CHEZMOI_APPLY_INVOKED_FILE" "$CHEZMOI_MANAGED_ARGS_FILE"

if HOME="$diff_home" XDG_CONFIG_HOME="$diff_xdg" TERRAPOD_CHEZMOI_CONFIG="$diff_config" PATH="$tmp_dir/bin:/usr/bin:/bin" \
  sh "$terrapod" apply >"$tmp_dir/apply-override-validation.out" 2>"$tmp_dir/apply-override-validation.err"; then
  fail "Terrapod apply fails when tpod alias is not managed with an explicit config override"
fi

apply_override_validation_error="$(cat "$tmp_dir/apply-override-validation.err")"

assert_contains \
  "$apply_override_validation_error" \
  "terrapod: post-apply validation failed: tpod alias is not managed (.local/bin/tpod missing)" \
  "Terrapod apply explains missing tpod alias managed target with an explicit config override"

assert_contains \
  "$apply_override_validation_error" \
  "Run 'tpod chezmoi -- --config $diff_config managed' to inspect managed targets, then rerun 'tpod apply'." \
  "Terrapod apply gives config-aware post-apply validation guidance with tpod"

assert_not_contains \
  "$apply_override_validation_error" \
  "Run 'terrapod chezmoi -- --config $diff_config managed'" \
  "Terrapod apply avoids old config-aware post-apply validation command"

lazy_home="$tmp_dir/lazy-lib-home"
lazy_state="$lazy_home/.local/state"
lazy_lib="$tmp_dir/lazy-lib/install-warnings.sh"
lazy_bin="$tmp_dir/lazy-lib-bin"
lazy_config="$tmp_dir/lazy-lib-chezmoi.toml"
mkdir -p "$lazy_home" "$lazy_state" "$lazy_bin" "$tmp_dir/lazy-lib"
# A complete managed setup config, so the run reaches the delegated chezmoi
# apply instead of failing preflight on missing managed setup keys.
render_complete_config macos-terminal \
  enableEditorStack=true enableAiCliTools=true \
  enableDevelopmentWorkspace=true enableMacosAppGroupTerminalApps=true \
  enableMacosAppGroupAutomation=true enableMacosAppGroupLauncher=true \
  enableMacosAppGroupDevelopmentApps=true enableMacosAppGroupMobileDev=true \
  enableMacosAppGroupBrowsers=true enableMacosAppGroupAiApps=true >"$lazy_config"

if [ -e "$lazy_lib" ]; then
  fail "lazy library fixture starts without the install warning library"
fi

# The stub apply creates the library mid-run, exactly as the first real apply does.
# Scan all args (not just $1): run_chezmoi_command prepends "--config <path>"
# ahead of the "apply" subcommand whenever TERRAPOD_CHEZMOI_CONFIG is set.
write_stub "$lazy_bin/chezmoi" \
  'is_apply=' \
  'for arg do' \
  '  if [ "$arg" = "apply" ]; then' \
  '    is_apply=1' \
  '  fi' \
  'done' \
  'if [ "$is_apply" = "1" ]; then' \
  '  mkdir -p "$(dirname "$LAZY_LIB_TARGET")"' \
  '  cp "$LAZY_LIB_SOURCE" "$LAZY_LIB_TARGET"' \
  '  HOME="$LAZY_HOME" XDG_STATE_HOME="$LAZY_STATE" sh -c '"'"'. "$1"; terrapod_install_warning_write mise-tools "mise tool install needs attention" "Rerun tpod apply."'"'"' sh "$LAZY_LIB_TARGET"' \
  '  printf "%s\n" "stub apply output"' \
  'fi' \
  'exit 0'

lazy_output="$(
  LAZY_LIB_TARGET="$lazy_lib" \
  LAZY_LIB_SOURCE="$repo_root/dot_local/lib/terrapod/install-warnings.sh" \
  LAZY_HOME="$lazy_home" \
  LAZY_STATE="$lazy_state" \
  HOME="$lazy_home" \
  XDG_STATE_HOME="$lazy_state" \
  TERRAPOD_INSTALL_WARNINGS_LIB="$lazy_lib" \
  TERRAPOD_PROFILE=macos-terminal \
  TERRAPOD_CHEZMOI_CONFIG="$lazy_config" \
  PATH="$lazy_bin:$PATH" \
    "$terrapod" apply 2>&1
)" || true

assert_contains \
  "$lazy_output" \
  "Remaining install warnings:" \
  "Terrapod apply reports warnings written by an apply that also installed the marker library"

assert_contains \
  "$lazy_output" \
  "mise-tools: mise tool install needs attention" \
  "Terrapod apply reads the marker library that appeared during the delegated apply"
