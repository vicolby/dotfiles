#!/usr/bin/env bash
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SCRIPT="$ROOT/home/.claude/install-plugins.sh"
PLUGIN="mattpocock-skills@claude-plugins-official"
TMP_ROOT=$(dotfiles_test_tmproot claude-plugins)
DOTFILES_TEST_CLEANUP_DIRS+=("$TMP_ROOT")
trap dotfiles_test_cleanup EXIT

command -v jq >/dev/null 2>&1 || fail "jq is required to run this test"
command -v nix >/dev/null 2>&1 || fail "nix is required to execute the activation hook"

jq -e --arg plugin "$PLUGIN" '.enabledPlugins[$plugin] == true' \
  "$ROOT/home/.claude/settings.json" >/dev/null || fail "settings.json does not enable $PLUGIN"
pass "settings enable $PLUGIN"

BIN="$TMP_ROOT/bin"
STATE="$TMP_ROOT/installed"
MARKETPLACE="$TMP_ROOT/marketplace"
ACTIVATION="$TMP_ROOT/activate.sh"
export PLUGIN_TEST_STATE="$STATE" PLUGIN_TEST_MARKETPLACE="$MARKETPLACE"
mkdir -p "$BIN"
cat > "$BIN/claude" <<'STUB'
#!/bin/bash
case "$*" in
  "plugin marketplace add anthropics/claude-plugins-official")
    [ "${PLUGIN_TEST_FAILURE:-}" != marketplace ] || exit 1
    [ -f "$PLUGIN_TEST_MARKETPLACE" ] || printf '%s\n' claude-plugins-official > "$PLUGIN_TEST_MARKETPLACE"
    ;;
  "plugin install mattpocock-skills@claude-plugins-official")
    [ -f "$PLUGIN_TEST_MARKETPLACE" ] || exit 1
    [ "${PLUGIN_TEST_FAILURE:-}" != install ] || exit 1
    [ -f "$PLUGIN_TEST_STATE" ] || printf '%s\n' mattpocock-skills@claude-plugins-official > "$PLUGIN_TEST_STATE"
    ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$BIN/claude"

DOTFILES_TEST_ROOT="$ROOT" DOTFILES_TEST_FIXTURE="$TMP_ROOT" \
  nix --extra-experimental-features nix-command eval --impure --raw --expr '
    let
      home = import (builtins.toPath (builtins.getEnv "DOTFILES_TEST_ROOT" + "/home.nix")) {
        config = {};
        lib.hm.dag.entryAfter = after: data: { inherit after data; };
        pkgs = { bash = ""; git = builtins.getEnv "DOTFILES_TEST_FIXTURE"; };
        user = "fixture";
      };
    in home.home.activation.installClaudePlugins.data
  ' > "$ACTIVATION" || fail "could not evaluate home.nix activation"

activate() {
  PATH="$BIN:$PATH" /bin/bash -c 'run() { "$@"; }; source "$1"' _ "$ACTIVATION"
}

activate >/dev/null || fail "activation failed on fresh machine"
[ -f "$STATE" ] && [ "$(cat "$STATE")" = "$PLUGIN" ] \
  || fail "fresh activation did not install $PLUGIN"
[ "$(cat "$MARKETPLACE")" = claude-plugins-official ] \
  || fail "fresh activation did not register the official marketplace"
pass "fresh activation registers the marketplace and installs $PLUGIN"

cp "$STATE" "$TMP_ROOT/installed.before"
cp "$MARKETPLACE" "$TMP_ROOT/marketplace.before"
activate >/dev/null || fail "activation failed on rerun"
cmp -s "$STATE" "$TMP_ROOT/installed.before" || fail "rerun changed installed state"
cmp -s "$MARKETPLACE" "$TMP_ROOT/marketplace.before" || fail "rerun changed marketplace state"
pass "rerun preserves installed state"

EMPTY="$TMP_ROOT/empty"
mkdir -p "$EMPTY"
out=$(PATH="$EMPTY" /bin/bash "$SCRIPT" 2>&1) || fail "script failed without claude"
assert_contains "$out" "claude not found" "missing claude gave no warning"
pass "missing claude is skipped with a warning"

export PLUGIN_TEST_STATE="$TMP_ROOT/failed-install"
out=$(PLUGIN_TEST_FAILURE=install activate 2>&1) || fail "install failure aborted activation"
assert_contains "$out" "plugin install $PLUGIN failed" "install failure was not reported"
[ ! -e "$PLUGIN_TEST_STATE" ] || fail "failed install left installed state"
pass "install failure warns without aborting"

export PLUGIN_TEST_MARKETPLACE="$TMP_ROOT/failed-marketplace"
out=$(PLUGIN_TEST_FAILURE=marketplace activate 2>&1) || fail "marketplace failure aborted activation"
assert_contains "$out" "marketplace add failed" "marketplace failure was not reported"
[ ! -e "$PLUGIN_TEST_MARKETPLACE" ] && [ ! -e "$PLUGIN_TEST_STATE" ] \
  || fail "failed registration left marketplace or installed state"
pass "marketplace failure warns without installing"
