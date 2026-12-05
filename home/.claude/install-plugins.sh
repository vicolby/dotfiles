#!/usr/bin/env bash
# Installs the Claude Code plugins that settings.json enables, so a fresh machine
# has them. Idempotent: plugins that are already installed are skipped.
# Run from home.nix activation; needs `claude` and `jq` on PATH.
set -u

plugins=(
  # Matt Pocock's skills; includes every skill of skills/engineering upstream.
  mattpocock-skills@claude-plugins-official
)

if ! command -v claude >/dev/null 2>&1; then
  echo "warning: claude not found, skipping plugin install (re-run ./rebuild.sh once the claude-code cask is installed)"
  exit 0
fi

installed=$(claude plugin list --json 2>/dev/null | jq -r '.[].id' 2>/dev/null) || installed=""

for plugin in "${plugins[@]}"; do
  if printf '%s\n' "$installed" | grep -Fxq "$plugin"; then
    echo "claude plugin $plugin already installed"
  else
    claude plugin install "$plugin" || echo "warning: claude plugin install $plugin failed"
  fi
done
