#!/bin/sh
set -eu

# Terrapod owns only the marked block of ~/.zshrc. Vendor installers that
# append to the file must not make chezmoi report it as changed.

repo_root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
. "$repo_root/tests/lib/harness.sh"
make_tmp_dir

home_dir="$tmp_dir/home"
mkdir -p "$home_dir"
: >"$tmp_dir/chezmoi.toml"
data='{"chezmoi":{"os":"linux","osRelease":{"id":"ubuntu","versionID":"24.04"}}}'
begin='# >>> Terrapod managed block >>>'
end='# <<< Terrapod managed block <<<'
vendor_line='export PATH="$HOME/.local/bin:$PATH"'

# --no-tty with stdin closed turns any chezmoi prompt into a failed command.
run_chezmoi() {
  chezmoi --config "$tmp_dir/chezmoi.toml" \
    --persistent-state "$tmp_dir/chezmoistate.boltdb" \
    --source "$repo_root" --destination "$home_dir" \
    --override-data "$data" --no-tty "$@" </dev/null
}

render() {
  run_chezmoi cat "$home_dir/.zshrc"
}

render >"$tmp_dir/fresh"
assert_equals "$(sed -n 1p "$tmp_dir/fresh")" "$begin" "a fresh .zshrc starts with the managed block"
assert_equals "$(tail -n 1 "$tmp_dir/fresh")" "$end" "a fresh .zshrc ends with the managed block"
assert_file_contains "$tmp_dir/fresh" "# Terminal Configuration" "the managed block carries the zsh configuration"

cp "$tmp_dir/fresh" "$home_dir/.zshrc"
render >"$tmp_dir/rerendered"
cmp -s "$tmp_dir/rerendered" "$tmp_dir/fresh" ||
  fail "rendering an up-to-date .zshrc should change nothing"
pass "rendering an up-to-date .zshrc changes nothing"

# Lines outside the block belong to the machine.
{
  printf '%s\n' "# prepended by a vendor"
  cat "$tmp_dir/fresh"
  printf '\n%s\n' "$vendor_line"
} >"$home_dir/.zshrc"
render >"$tmp_dir/with-vendor"
cmp -s "$tmp_dir/with-vendor" "$home_dir/.zshrc" ||
  fail "lines before and after the managed block should be kept as they are"
pass "lines before and after the managed block are kept as they are"

# A stale block is rewritten in place.
{
  printf '%s\n' "# prepended by a vendor"
  printf '%s\n%s\n%s\n' "$begin" "alias stale=true" "$end"
  printf '\n%s\n' "$vendor_line"
} >"$home_dir/.zshrc"
render >"$tmp_dir/refreshed"
assert_file_not_contains "$tmp_dir/refreshed" "alias stale=true" "a stale managed block is replaced"
cmp -s "$tmp_dir/refreshed" "$tmp_dir/with-vendor" ||
  fail "refreshing a stale block should keep the lines around it"
pass "refreshing a stale block keeps the lines around it"

# A .zshrc without both markers predates the block. The one Terrapod wrote
# whole ends with the wcd helper; what a vendor appended after it moves below
# the block.
sed '1,3d;$d' "$tmp_dir/fresh" >"$tmp_dir/whole"
assert_equals "$(tail -n 1 "$tmp_dir/whole")" "}" "the fully managed body ends with the wcd helper"
{
  cat "$tmp_dir/whole"
  printf '\n%s\n' "$vendor_line"
} >"$home_dir/.zshrc"
render >"$tmp_dir/migrated"
{
  cat "$tmp_dir/fresh"
  printf '\n%s\n' "$vendor_line"
} >"$tmp_dir/expected-migrated"
cmp -s "$tmp_dir/migrated" "$tmp_dir/expected-migrated" ||
  fail "moving a fully managed .zshrc to the block should keep the lines appended after it"
pass "moving a fully managed .zshrc to the block keeps the lines appended after it"

printf '%s\n' "# the user's own .zshrc" "$vendor_line" >"$home_dir/.zshrc"
render >"$tmp_dir/replaced"
cmp -s "$tmp_dir/replaced" "$tmp_dir/fresh" ||
  fail "any other .zshrc without markers should be replaced by the managed block"
pass "any other .zshrc without markers is replaced by the managed block"

printf '%s\n' "$begin" "# the end marker was deleted" "$vendor_line" >"$home_dir/.zshrc"
render >"$tmp_dir/unterminated"
cmp -s "$tmp_dir/unterminated" "$tmp_dir/fresh" ||
  fail "a block without its end marker should be replaced whole"
pass "a block without its end marker is replaced whole"

# The reported problem: an append after apply used to prompt on every apply.
rm -f "$home_dir/.zshrc"
run_chezmoi apply "$home_dir/.zshrc" || fail "the first apply should write .zshrc"
printf '\n%s\n' "$vendor_line" >>"$home_dir/.zshrc"
cp "$home_dir/.zshrc" "$tmp_dir/appended"
run_chezmoi apply "$home_dir/.zshrc" >"$tmp_dir/apply-output" 2>&1 ||
  fail "apply after a vendor append should not prompt: $(cat "$tmp_dir/apply-output")"
pass "apply after a vendor append does not prompt"
cmp -s "$home_dir/.zshrc" "$tmp_dir/appended" ||
  fail "apply after a vendor append should leave .zshrc unchanged"
pass "apply after a vendor append leaves .zshrc unchanged"
assert_equals "$(run_chezmoi status "$home_dir/.zshrc")" "" "chezmoi reports no change after a vendor append"

# Edits inside the block are replaced, and chezmoi does not ask about them.
sed 's/^alias lg="lazygit"$/alias lg="lazygit --edited"/' "$tmp_dir/appended" >"$home_dir/.zshrc"
assert_file_contains "$home_dir/.zshrc" 'alias lg="lazygit --edited"' "the in-block edit is in place before apply"
run_chezmoi apply "$home_dir/.zshrc" >"$tmp_dir/apply-output" 2>&1 ||
  fail "apply after an in-block edit should not prompt: $(cat "$tmp_dir/apply-output")"
cmp -s "$home_dir/.zshrc" "$tmp_dir/appended" ||
  fail "apply should restore the block and keep the appended line"
pass "apply restores an edited block and keeps the appended line"

# The move from the fully managed file happens in a routine apply.
{
  cat "$tmp_dir/whole"
  printf '\n%s\n' "$vendor_line"
} >"$home_dir/.zshrc"
run_chezmoi apply "$home_dir/.zshrc" >"$tmp_dir/apply-output" 2>&1 ||
  fail "apply should move a fully managed .zshrc to the block: $(cat "$tmp_dir/apply-output")"
cmp -s "$home_dir/.zshrc" "$tmp_dir/expected-migrated" ||
  fail "apply should keep the line appended to a fully managed .zshrc"
pass "apply moves a fully managed .zshrc to the block and keeps the appended line"
