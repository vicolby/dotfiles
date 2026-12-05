#!/usr/bin/env bash
# Installs the Claude Code plugins that settings.json enables, so a fresh machine
# has them.
# Run from home.nix activation; needs `claude` on PATH.
set -u

plugins=(
  # Matt Pocock's skills; includes every skill of skills/engineering upstream.
  mattpocock-skills@claude-plugins-official
)

if ! command -v claude >/dev/null 2>&1; then
  echo "warning: claude not found, skipping plugin install (re-run ./rebuild.sh once the claude-code cask is installed)"
  exit 0
fi

claude plugin marketplace add anthropics/claude-plugins-official || {
  echo "warning: claude plugin marketplace add failed"
  exit 0
}

for plugin in "${plugins[@]}"; do
  claude plugin install "$plugin" || echo "warning: claude plugin install $plugin failed"
done
