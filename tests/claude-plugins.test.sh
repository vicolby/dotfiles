#!/usr/bin/env bash
# Checks that the Claude plugin install step is wired into home.nix and is
# idempotent, using a stub `claude` (no network, no real plugin state).
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SCRIPT="$ROOT/home/.claude/install-plugins.sh"
PLUGIN="mattpocock-skills@claude-plugins-official"
TMP_ROOT=$(dotfiles_test_tmproot claude-plugins)

command -v jq >/dev/null 2>&1 || fail "jq is required to run this test"

# --- static wiring ------------------------------------------------------------
grep -q "$PLUGIN\": true" "$ROOT/home/.claude/settings.json" \
  || fail "settings.json does not enable $PLUGIN"
grep -q "$PLUGIN" "$SCRIPT" || fail "install script does not list $PLUGIN"
grep -q 'home.activation.installClaudePlugins' "$ROOT/home.nix" \
  || fail "home.nix has no installClaudePlugins activation step"
grep -q 'home/.claude/install-plugins.sh' "$ROOT/home.nix" \
  || fail "home.nix does not run install-plugins.sh"
pass "plugin install is wired into home.nix"

# --- stub claude ----------------------------------------------------------------
BIN="$TMP_ROOT/bin"
STATE="$TMP_ROOT/installed"
LOG="$TMP_ROOT/calls.log"
mkdir -p "$BIN"
: > "$STATE"
cat > "$BIN/claude" <<STUB
#!/usr/bin/env bash
echo "\$*" >> "$LOG"
case "\$1 \$2" in
  "plugin list")
    printf '['; sep=''
    while read -r id; do printf '%s{"id":"%s"}' "\$sep" "\$id"; sep=','; done < "$STATE"
    printf ']\n' ;;
  "plugin install") echo "\$3" >> "$STATE" ;;
esac
STUB
chmod +x "$BIN/claude"

installs() { grep -c '^plugin install' "$LOG" 2>/dev/null || true; }

# --- fresh machine: installs once -------------------------------------------------
PATH="$BIN:$PATH" bash "$SCRIPT" >/dev/null || fail "script failed on fresh machine"
[ "$(installs)" = 1 ] || fail "expected exactly one install on fresh machine"
grep -qx "plugin install $PLUGIN" "$LOG" || fail "installed the wrong plugin"
pass "fresh machine installs $PLUGIN"

# --- second run: idempotent -------------------------------------------------------
PATH="$BIN:$PATH" bash "$SCRIPT" >/dev/null || fail "script failed on rerun"
[ "$(installs)" = 1 ] || fail "rerun installed again"
pass "rerun is a no-op"

# --- claude missing: warn and succeed (cask not installed yet) --------------------
EMPTY="$TMP_ROOT/empty"
mkdir -p "$EMPTY"
out=$(PATH="$EMPTY:/usr/bin:/bin" /bin/bash "$SCRIPT" 2>&1) || fail "script failed without claude"
assert_contains "$out" "claude not found" "missing claude gave no warning"
pass "missing claude is skipped with a warning"

# --- install failure does not abort activation -------------------------------------
: > "$STATE"
cat > "$BIN/claude" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "plugin list") echo '[]' ;;
  *) exit 1 ;;
esac
STUB
out=$(PATH="$BIN:$PATH" bash "$SCRIPT" 2>&1) || fail "install failure aborted the script"
assert_contains "$out" "failed" "install failure was not reported"
pass "install failure warns without aborting"
