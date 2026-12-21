#!/usr/bin/env bash
#
# Install the Claude Code plugins and MCP servers this setup uses, and the
# permission rules that go with them, so a new machine gets them from
# bootstrap.sh instead of by hand.  Idempotent: what is there already is
# left alone, so it is safe to run every time.
#
#   marketplaces  claude-plugins-official, and this repo's own (local),
#                 registered where it is in the repo: Claude Code does not
#                 load a plugin whose manifest is a link to outside it, and
#                 main.py links ~/.claude/plugins/local file by file.
#   plugins       pyright-lsp, typescript-lsp (JS too), bash-lsp: language
#                 servers for the agent, diagnostics after each edit and
#                 symbol lookup.  emacs-eval, review-loop, ralph.  backlog
#                 (a third party's) on the personal profile only.
#   MCP           chiasmus: call graphs and impact analysis (yogthos/chiasmus).
#   permissions   chiasmus_map and chiasmus_graph run without asking; solve
#                 and search, which need API keys of their own, never run.
#
# The language servers themselves are in the Brewfile, chiasmus in
# bootstrap.sh's npm section.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_MARKETPLACE="$REPO_ROOT/files/.claude/plugins/local"
SETTINGS="$HOME/.claude/settings.json"
PROFILE="${DOTFILES_PROFILE:-personal}"

if ! command -v claude >/dev/null; then
  echo "install_claude_plugins: claude not found, nothing installed" >&2
  exit 0
fi
command -v jq >/dev/null || { echo "install_claude_plugins: jq not found" >&2; exit 1; }

# name source [path]: add the marketplace, or move it to SOURCE.
marketplace() {
  local name=$1 source=$2 have
  have=$(claude plugin marketplace list --json \
           | jq -r --arg n "$name" '.[] | select(.name == $n) | (.path // .repo // "")')
  if [[ "$have" == "$source" ]]; then
    return
  fi
  if [[ -n "$have" ]]; then
    claude plugin marketplace remove "$name" >/dev/null
  fi
  claude plugin marketplace add "$source" >/dev/null
  echo "install_claude_plugins: marketplace $name from $source"
}

marketplace claude-plugins-official anthropics/claude-plugins-official
marketplace local "$LOCAL_MARKETPLACE"
if [[ "$PROFILE" != work ]]; then
  marketplace dev-agent-backlog farra/dev-agent-backlog
fi

plugins=(
  pyright-lsp@claude-plugins-official
  typescript-lsp@claude-plugins-official
  bash-lsp@local
  emacs-eval@local
  review-loop@local
  ralph@local
)
if [[ "$PROFILE" != work ]]; then
  plugins+=(backlog@dev-agent-backlog)
fi

installed=$(claude plugin list --json)
for plugin in "${plugins[@]}"; do
  state=$(jq -r --arg id "$plugin" \
            '.[] | select(.id == $id) | if (.errors // []) == [] then "ok" else "broken" end' \
            <<<"$installed")
  case "$state" in
    ok) continue ;;
    broken) claude plugin uninstall "$plugin" >/dev/null 2>&1 || true ;;
  esac
  claude plugin install "$plugin" --scope user >/dev/null
  echo "install_claude_plugins: installed $plugin"
done

# chiasmus: installed by bootstrap.sh (npm, pinned).
if command -v chiasmus >/dev/null; then
  if ! claude mcp get chiasmus >/dev/null 2>&1; then
    claude mcp add --scope user chiasmus -- "$(command -v chiasmus)" >/dev/null
    echo "install_claude_plugins: MCP server chiasmus"
  fi
else
  echo "install_claude_plugins: chiasmus not on PATH, MCP server not added" >&2
fi

mkdir -p "$(dirname "$SETTINGS")"
[[ -f "$SETTINGS" ]] || printf '{}\n' > "$SETTINGS"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
jq '
  def add($xs): ((. // []) + $xs) | unique;
  .permissions //= {}
  | .permissions.allow |= add(["mcp__chiasmus__chiasmus_map", "mcp__chiasmus__chiasmus_graph"])
  | .permissions.deny |= add(["mcp__chiasmus__chiasmus_solve", "mcp__chiasmus__chiasmus_search"])
' "$SETTINGS" > "$tmp"
jq -e . "$tmp" >/dev/null
cat "$tmp" > "$SETTINGS"
